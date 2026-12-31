import SwiftUI
import UIKit
import WebKit

enum TrailDocument: Equatable {
    case waiting
    case guide(String)
    case adPage(URL)
}

enum TrailBrowserEvent {
    case guideReady, guideFailed
    case popup(Bool)
}

struct TrailBrowser: UIViewRepresentable {
    let url: URL
    let active: Bool
    let report: (TrailBrowserEvent) -> Void

    @MainActor static func prepareStorage() async {
        var caches: Set<String> = [
            WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache,
            WKWebsiteDataTypeFetchCache, WKWebsiteDataTypeServiceWorkerRegistrations
        ]
        if #unavailable(iOS 26.2) { caches.insert(WKWebsiteDataTypeOfflineWebApplicationCache) }
        await WKWebsiteDataStore.default().removeData(ofTypes: caches, modifiedSince: .distantPast)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> WKWebView {
        let settings = WKWebViewConfiguration()
        settings.userContentController = WKUserContentController()
        settings.allowsInlineMediaPlayback = true
        settings.mediaTypesRequiringUserActionForPlayback = []
        settings.websiteDataStore = .default()
        settings.defaultWebpagePreferences.preferredContentMode = .mobile
        settings.defaultWebpagePreferences.allowsContentJavaScript = true

        let surface = WKWebView(frame: .zero, configuration: settings)
        surface.allowsLinkPreview = true
        surface.scrollView.bounces = true
        surface.scrollView.isScrollEnabled = true
        surface.allowsBackForwardNavigationGestures = true

        #if DEBUG
        surface.isInspectable = true
        #endif

        context.coordinator.attach(surface)
        return surface
    }

    func updateUIView(_ surface: WKWebView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.loadPendingIfReady()
    }

    static func dismantleUIView(_ surface: WKWebView, coordinator: Coordinator) {
        coordinator.detach()
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, UIGestureRecognizerDelegate {
        var parent: TrailBrowser
        private weak var surface: WKWebView?
        private var auxiliary: WKWebView?
        private weak var auxiliaryCloseButton: UIButton?
        private var isAgentReady = false
        private var loadedURL: URL?

        init(_ parent: TrailBrowser) {
            self.parent = parent
        }

        func attach(_ surface: WKWebView) {
            self.surface = surface
            surface.navigationDelegate = self
            surface.uiDelegate = self
            if let blank = URL(string: "about:blank") {
                surface.load(URLRequest(url: blank))
            } else {
                isAgentReady = true
                loadPendingIfReady()
            }
        }

        func detach() {
            removeAuxiliary()
            if let surface { stop(surface) }
            surface = nil
        }

        private func stop(_ view: WKWebView) {
            view.navigationDelegate = nil
            view.uiDelegate = nil
            view.stopLoading()
            view.pauseAllMediaPlayback(completionHandler: nil)
            view.closeAllMediaPresentations(completionHandler: nil)
            view.setCameraCaptureState(.none, completionHandler: nil)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation?) {
            guard webView === surface, isAgentReady == false else { return }

            webView.evaluateJavaScript("navigator.userAgent") { [weak self, weak webView] result, error in
                guard let self, let webView, webView === self.surface else { return }

                if error == nil,
                   let base = result as? String,
                   base.isEmpty == false {
                    webView.customUserAgent = Self.safariAgent(from: base)
                }

                self.isAgentReady = true
                self.loadPendingIfReady()
            }
        }

        private static func safariAgent(from base: String) -> String {
            guard base.contains("Version/") == false else { return base }

            var version = "\(ProcessInfo.processInfo.operatingSystemVersion.majorVersion).0"
            if let match = base.range(of: #"OS (\d+)_(\d+)"#, options: .regularExpression) {
                version = base[match].dropFirst(3).replacingOccurrences(of: "_", with: ".")
            }

            var agent = base
            if let range = agent.range(of: " Mobile/") {
                agent.replaceSubrange(range, with: " Version/\(version) Mobile/")
            } else {
                agent += " Version/\(version)"
            }

            if agent.contains("Safari/") == false {
                agent += " Safari/604.1"
            }
            return agent
        }

        func loadPendingIfReady() {
            guard isAgentReady, let surface, parent.url != loadedURL else { return }
            loadedURL = parent.url
            surface.load(URLRequest(url: parent.url))
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
        ) {
            guard let waypoint = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }

            if openSystemDestinationIfNeeded(waypoint) {
                decisionHandler(.cancel)
                return
            }

            decisionHandler(.allow)
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            guard navigationAction.targetFrame == nil else { return nil }

            if let waypoint = navigationAction.request.url,
               openSystemDestinationIfNeeded(waypoint) {
                return nil
            }

            guard let surface else { return nil }
            let aux = WKWebView(frame: surface.bounds, configuration: configuration)
            aux.navigationDelegate = self
            aux.uiDelegate = self
            aux.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            aux.backgroundColor = webView.backgroundColor
            aux.isOpaque = webView.isOpaque
            aux.allowsLinkPreview = true
            aux.scrollView.bounces = true
            aux.scrollView.isScrollEnabled = true
            aux.allowsBackForwardNavigationGestures = false
            aux.customUserAgent = nil
            installAuxCloseGesture(on: aux)

            #if DEBUG
            aux.isInspectable = true
            #endif

            removeAuxiliary()
            surface.addSubview(aux)
            auxiliary = aux
            installCloseButton(host: surface)
            parent.report(.popup(true))
            return aux
        }

        func webViewDidClose(_ webView: WKWebView) {
            guard webView === auxiliary else { return }
            closeAuxiliary()
        }

        func webView(
            _ view: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
            initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
            decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void
        ) {
            guard parent.active, view === (auxiliary ?? surface), type == .camera,
                  frame.isMainFrame, origin.protocol == "https", let url = view.url,
                  TrailResources.isPublicPage(url), url.host?.lowercased() == origin.host.lowercased() else {
                decisionHandler(.deny)
                return
            }
            view.evaluateJavaScript("navigator.userActivation?.isActive === true", in: frame, in: .defaultClient) {
                [weak self, weak view] result in
                guard let self, let view, parent.active, view === (auxiliary ?? surface),
                      view.url == url,
                      case .success(let active) = result, active as? Bool == true else {
                    decisionHandler(.deny)
                    return
                }
                decisionHandler(.prompt)
            }
        }

        private func installAuxCloseGesture(on webView: WKWebView) {
            let gesture = UIScreenEdgePanGestureRecognizer(
                target: self,
                action: #selector(handleAuxCloseGesture(_:))
            )
            gesture.edges = .left
            gesture.cancelsTouchesInView = false
            gesture.delegate = self
            webView.addGestureRecognizer(gesture)
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let webView = gestureRecognizer.view as? WKWebView else { return false }
            return webView === auxiliary
        }

        @objc private func handleAuxCloseGesture(_ gesture: UIScreenEdgePanGestureRecognizer) {
            guard let webView = gesture.view as? WKWebView,
                  webView === auxiliary else {
                return
            }

            let translationX = max(0, gesture.translation(in: webView).x)
            let width = max(webView.bounds.width, 1)

            switch gesture.state {
            case .began, .changed:
                let progress = min(translationX / width, 1)
                webView.transform = CGAffineTransform(translationX: min(translationX, width), y: 0)
                webView.layer.shadowColor = UIColor.black.cgColor
                webView.layer.shadowOpacity = Float(0.18 * (1 - progress))
                webView.layer.shadowRadius = 10
                webView.layer.shadowOffset = CGSize(width: -4, height: 0)

            case .ended:
                let velocityX = gesture.velocity(in: webView).x
                let shouldTrigger = translationX > width * 0.25 || velocityX > 500

                if shouldTrigger, webView.canGoBack {
                    restoreAuxPosition(webView)
                    webView.goBack()
                } else if shouldTrigger {
                    let remaining = max(width - translationX, 0)
                    let duration = min(max(TimeInterval(remaining / max(velocityX, 900)), 0.12), 0.28)

                    UIView.animate(
                        withDuration: duration,
                        delay: 0,
                        options: [.curveEaseOut, .allowUserInteraction]
                    ) {
                        webView.transform = CGAffineTransform(translationX: width, y: 0)
                    } completion: { [weak self, weak webView] _ in
                        guard let self,
                              let webView,
                              webView === self.auxiliary else {
                            return
                        }
                        self.closeAuxiliary()
                    }
                } else {
                    restoreAuxPosition(webView)
                }

            case .cancelled, .failed:
                restoreAuxPosition(webView)

            default:
                break
            }
        }

        private func restoreAuxPosition(_ webView: WKWebView) {
            UIView.animate(
                withDuration: 0.2,
                delay: 0,
                options: [.curveEaseOut, .allowUserInteraction]
            ) {
                webView.transform = .identity
            } completion: { _ in
                webView.layer.shadowOpacity = 0
            }
        }

        private func removeAuxiliary() {
            auxiliaryCloseButton?.removeFromSuperview()
            auxiliaryCloseButton = nil
            if let auxiliary {
                stop(auxiliary)
                auxiliary.removeFromSuperview()
            }
            auxiliary = nil
        }

        private func closeAuxiliary() {
            guard auxiliary != nil else { return }
            removeAuxiliary()
            parent.report(.popup(false))
            guard let surface else { return }
            let current = surface.url?.absoluteString ?? ""
            if current.isEmpty || current == "about:blank" {
                surface.load(URLRequest(url: parent.url))
            }
        }

        @objc private func closeAuxiliaryTapped() {
            closeAuxiliary()
        }

        private func installCloseButton(host: UIView) {
            let button = UIButton(type: .system)
            button.accessibilityLabel = "Close window"
            button.setTitle("✕", for: .normal)
            button.titleLabel?.font = .systemFont(ofSize: 18, weight: .bold)
            button.tintColor = .white
            button.backgroundColor = UIColor.black.withAlphaComponent(0.55)
            button.layer.cornerRadius = 18
            button.translatesAutoresizingMaskIntoConstraints = false
            button.addTarget(self, action: #selector(closeAuxiliaryTapped), for: .touchUpInside)
            host.addSubview(button)
            NSLayoutConstraint.activate([
                button.widthAnchor.constraint(equalToConstant: 36),
                button.heightAnchor.constraint(equalToConstant: 36),
                button.topAnchor.constraint(equalTo: host.safeAreaLayoutGuide.topAnchor, constant: 10),
                button.trailingAnchor.constraint(equalTo: host.safeAreaLayoutGuide.trailingAnchor, constant: -14)
            ])
            auxiliaryCloseButton = button
        }

        static func topController(from webView: WKWebView) -> UIViewController? {
            var root = webView.window?.rootViewController
            if root == nil {
                root = UIApplication.shared.connectedScenes
                    .compactMap { $0 as? UIWindowScene }
                    .flatMap { $0.windows }
                    .first { $0.isKeyWindow }?
                    .rootViewController
            }
            var top = root
            while let presented = top?.presentedViewController { top = presented }
            return top
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptAlertPanelWithMessage message: String,
            initiatedByFrame _: WKFrameInfo,
            completionHandler: @escaping @MainActor () -> Void
        ) {
            guard let controller = Self.topController(from: webView) else {
                completionHandler()
                return
            }
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
            controller.present(alert, animated: true)
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptConfirmPanelWithMessage message: String,
            initiatedByFrame _: WKFrameInfo,
            completionHandler: @escaping @MainActor (Bool) -> Void
        ) {
            guard let controller = Self.topController(from: webView) else {
                completionHandler(false)
                return
            }
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Отмена", style: .cancel) { _ in completionHandler(false) })
            alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(true) })
            controller.present(alert, animated: true)
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptTextInputPanelWithPrompt prompt: String,
            defaultText: String?,
            initiatedByFrame _: WKFrameInfo,
            completionHandler: @escaping @MainActor (String?) -> Void
        ) {
            guard let controller = Self.topController(from: webView) else {
                completionHandler(nil)
                return
            }
            let alert = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
            alert.addTextField { $0.text = defaultText }
            alert.addAction(UIAlertAction(title: "Отмена", style: .cancel) { _ in completionHandler(nil) })
            alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak alert] _ in
                completionHandler(alert?.textFields?.first?.text)
            })
            controller.present(alert, animated: true)
        }

        private func openSystemDestinationIfNeeded(_ waypoint: URL) -> Bool {
            guard let scheme = waypoint.scheme?.lowercased() else { return false }

            if Self.isStoreWaypoint(waypoint) {
                UIApplication.shared.open(waypoint)
                return true
            }

            if let storeWaypoint = Self.bankStoreFallback(for: waypoint) {
                if ["http", "https"].contains(scheme) {
                    guard Self.looksLikeBankLaunch(waypoint) else { return false }
                    UIApplication.shared.open(
                        waypoint,
                        options: [.universalLinksOnly: true]
                    ) { success in
                        guard success == false else { return }
                        DispatchQueue.main.async {
                            UIApplication.shared.open(storeWaypoint)
                        }
                    }
                    return true
                }

                UIApplication.shared.open(waypoint) { success in
                    guard success == false else { return }
                    DispatchQueue.main.async {
                        UIApplication.shared.open(storeWaypoint)
                    }
                }
                return true
            }

            let inlineSchemes = ["http", "https", "about", "data", "blob", "javascript"]
            guard inlineSchemes.contains(scheme) == false else { return false }

            UIApplication.shared.open(waypoint)
            return true
        }

        private static func isStoreWaypoint(_ waypoint: URL) -> Bool {
            let scheme = waypoint.scheme?.lowercased() ?? ""
            if ["itms-apps", "itms-appss", "itms-services"].contains(scheme) {
                return true
            }

            guard ["http", "https"].contains(scheme),
                  let host = waypoint.host?.lowercased() else {
                return false
            }

            return host == "apps.apple.com"
                || host.hasSuffix(".apps.apple.com")
                || host == "itunes.apple.com"
                || host.hasSuffix(".itunes.apple.com")
        }

        private static func bankStoreFallback(for waypoint: URL) -> URL? {
            let value = waypoint.absoluteString.lowercased()
            let scheme = waypoint.scheme?.lowercased() ?? ""

            if value.contains("koho") || scheme == "koho" {
                return URL(string: "https://apps.apple.com/app/id1091010942")
            }

            let hostParts = (waypoint.host?.lowercased() ?? "").split(separator: ".")
            let isNeo = value.contains("neofinancial")
                || value.contains("neo-financial")
                || scheme == "neo"
                || scheme == "neofinancial"
                || hostParts.contains("neo")

            if isNeo {
                return URL(string: "https://apps.apple.com/app/id1495268044")
            }

            return nil
        }

        private static func looksLikeBankLaunch(_ waypoint: URL) -> Bool {
            let value = waypoint.absoluteString.lowercased()
            let host = waypoint.host?.lowercased() ?? ""
            let markers = [
                "app.link",
                "onelink.me",
                "mobile",
                "openapp",
                "open-app",
                "deeplink",
                "deep-link",
                "switch-to-app",
                "launch",
                "redirect"
            ]

            if markers.contains(where: value.contains) {
                return true
            }

            return host.hasPrefix("app.")
                || host.hasPrefix("link.")
                || host.hasPrefix("go.")
        }
    }
}

struct TrailGuideBrowser: UIViewRepresentable {
    let html: String
    let active: Bool
    let report: (TrailBrowserEvent) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.preferredContentMode = .mobile
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        let view = WKWebView(frame: .zero, configuration: config)
        view.isHidden = true
        view.isOpaque = false
        view.backgroundColor = .clear
        view.underPageBackgroundColor = .clear
        view.scrollView.contentInsetAdjustmentBehavior = .never
        view.allowsLinkPreview = false
        view.navigationDelegate = context.coordinator
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        guard active, coordinator.loadedHTML != html else { return }
        coordinator.ready = false
        view.isHidden = true
        coordinator.loadedHTML = html
        coordinator.navigation = view.loadHTMLString(html, baseURL: nil)
    }

    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        view.navigationDelegate = nil
        view.stopLoading()
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        var parent: TrailGuideBrowser
        var loadedHTML: String?
        var navigation: WKNavigation?
        var ready = false

        init(_ parent: TrailGuideBrowser) {
            self.parent = parent
        }

        func webView(
            _ view: WKWebView, decidePolicyFor action: WKNavigationAction,
            decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
        ) {
            let request = action.request
            let top = action.targetFrame?.isMainFrame == true
            let local = !ready && top && action.navigationType == .other
                && request.url?.absoluteString == "about:blank"
            decisionHandler(local ? .allow : .cancel)
            if parent.active, ready, top, action.sourceFrame.isMainFrame,
               action.navigationType == .linkActivated, !action.shouldPerformDownload,
               request.httpMethod == "GET", request.httpBody == nil, request.httpBodyStream == nil,
               let privacyURL = TrailResources.privacyURL, request.url?.absoluteString == privacyURL.absoluteString {
                UIApplication.shared.open(privacyURL)
            }
        }

        func webView(_ view: WKWebView, didFinish navigation: WKNavigation?) {
            guard let navigation, navigation === self.navigation else { return }
            ready = true
            view.isHidden = false
            parent.report(.guideReady)
        }

        func webView(_ view: WKWebView, didFailProvisionalNavigation navigation: WKNavigation?, withError error: Error) {
            if navigation === self.navigation { parent.report(.guideFailed) }
        }

        func webView(_ view: WKWebView, didFail navigation: WKNavigation?, withError error: Error) {
            if navigation === self.navigation { parent.report(.guideFailed) }
        }

        func webViewWebContentProcessDidTerminate(_ view: WKWebView) {
            parent.report(.guideFailed)
        }
    }
}
