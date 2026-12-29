import SwiftUI
import UIKit
import WebKit

enum TrailDocument: Equatable {
    case waiting
    case guide(String)
    case offer(URL)
}

struct TrailConnection: Equatable {
    let online: Bool
    let recovery: Int
    let active: Bool
}

enum TrailBrowserEvent {
    case guideReady, guideFailed, offerFailed, offerCommitted, forceExit, recovered, close
    case pageExit(Bool)
}

struct TrailBrowser: UIViewRepresentable {
    let document: TrailDocument
    let connection: TrailConnection
    let checkPageExit: Bool
    let report: (TrailBrowserEvent) -> Void

    private static let cleanup = Task { @MainActor in
        var caches: Set<String> = [
            WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache,
            WKWebsiteDataTypeFetchCache, WKWebsiteDataTypeServiceWorkerRegistrations
        ]
        if #unavailable(iOS 26.2) { caches.insert(WKWebsiteDataTypeOfflineWebApplicationCache) }
        await WKWebsiteDataStore.default().removeData(ofTypes: caches, modifiedSince: .distantPast)
    }

    @MainActor static func prepareStorage() async {
        await cleanup.value
    }

    @MainActor final class Coordinator {
        let browser: WKWebView
        fileprivate var session: TrailPageSession?

        init() {
            let config = WKWebViewConfiguration()
            config.websiteDataStore = .default()
            config.allowsInlineMediaPlayback = true
            config.defaultWebpagePreferences.preferredContentMode = .mobile
            config.defaultWebpagePreferences.allowsContentJavaScript = false
            config.preferences.javaScriptCanOpenWindowsAutomatically = false
            browser = WKWebView(frame: .zero, configuration: config)
            browser.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            browser.isHidden = true
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.addSubview(context.coordinator.browser)
        return container
    }

    func updateUIView(_ container: UIView, context: Context) {
        let coordinator = context.coordinator
        if let current = coordinator.session, current.document == document {
            current.report = report
            current.update(connection)
            return
        }

        // A new delegate owns each document. Keep the same web view and discard old callbacks.
        coordinator.session?.stop()
        coordinator.session = nil
        guard document != .waiting else { return }
        let session = TrailPageSession(coordinator.browser, document: document, connection: connection,
                                       checkPageExit: checkPageExit, report: report)
        coordinator.session = session
        session.begin()
    }

    static func dismantleUIView(_ container: UIView, coordinator: Coordinator) {
        coordinator.session?.stop()
        coordinator.session = nil
    }
}

@MainActor
private final class TrailPageSession: NSObject, WKNavigationDelegate {
    @MainActor private final class Window {
        let view: WKWebView
        var navigation: WKNavigation?
        var expectedURL: URL?
        var committed = false
        var failed = false
        var nextGET: URL?
        var currentGET: URL?
        var generation = 0
        var interrupted: (navigation: WKNavigation, url: URL)?
        var replay: WKNavigation?

        init(_ view: WKWebView) {
            self.view = view
        }

        func stop() {
            view.navigationDelegate = nil
            view.uiDelegate = nil
            view.stopLoading()
            view.pauseAllMediaPlayback(completionHandler: nil)
            view.closeAllMediaPresentations(completionHandler: nil)
            view.setCameraCaptureState(.none, completionHandler: nil)
            view.isHidden = true
        }
    }

    let document: TrailDocument
    var report: (TrailBrowserEvent) -> Void
    private var connection: TrailConnection
    private let main: Window
    private let checkPageExit: Bool
    private var exitTimeout: Task<Void, Never>?
    private var popup: Window?
    private var visible: Window { popup ?? main }
    private var forwardSwipe: UIScreenEdgePanGestureRecognizer?
    private var stopped = false
    private var failureReport: Task<Void, Never>?
    private var readyToLoad = false
    private var alert: UIAlertController?
    private var answer: ((Bool, String?) -> Void)?

    private var isOffer: Bool {
        if case .offer = document { return true }
        return false
    }

    init(_ view: WKWebView, document: TrailDocument, connection: TrailConnection, checkPageExit: Bool,
         report: @escaping (TrailBrowserEvent) -> Void) {
        self.document = document
        self.connection = connection
        self.report = report
        self.checkPageExit = checkPageExit
        main = Window(view)
        super.init()
    }

    func begin() {
        let view = main.view
        if isOffer && checkPageExit {
            view.configuration.userContentController.add(self, contentWorld: .defaultClient, name: "trailExit")
        }
        view.navigationDelegate = self
        view.uiDelegate = self
        view.allowsLinkPreview = isOffer
        view.allowsBackForwardNavigationGestures = false
        view.scrollView.contentInsetAdjustmentBehavior = isOffer ? .automatic : .never
        view.isOpaque = isOffer
        view.backgroundColor = isOffer ? .black : .clear
        view.underPageBackgroundColor = view.backgroundColor
        Task { [weak self] in
            await TrailBrowser.prepareStorage()
            guard let self, !stopped else { return }
            readyToLoad = true
            loadIfActive()
        }
    }

    private func loadIfActive() {
        guard readyToLoad, connection.active else { return }
        readyToLoad = false
        switch document {
        case .waiting:
            return
        case .guide(let html):
            main.navigation = main.view.loadHTMLString(html, baseURL: nil)
        case .offer(let url):
            guard connection.online, TrailResources.isPublicPage(url) else {
                fail(main)
                return
            }
            main.expectedURL = url
            main.navigation = main.view.load(URLRequest(url: url))
        }
        if main.navigation == nil { fail(main) }
    }

    func update(_ next: TrailConnection) {
        guard !stopped, connection != next else { return }
        connection = next
        // A load or cancellation can immediately invoke a delegate. Leave updateUIView first.
        Task { [weak self] in
            guard let self, !stopped, connection == next else { return }
            applyConnection()
        }
    }

    private func applyConnection() {
        if !connection.active || !connection.online { restoreExit() }
        if isOffer, !connection.online {
            guard main.committed else {
                fail(main)
                return
            }
            let page = visible
            if let replay = page.replay, page.navigation === replay {
                page.replay = nil
                page.view.stopLoading()
                if let url = page.currentGET, url == page.view.url {
                    page.interrupted = (replay, url)
                }
            }
        }
        loadIfActive()
        resumeIfNeeded()
    }

    func stop() {
        failureReport?.cancel()
        guard !stopped else { return }
        stopped = true
        exitTimeout?.cancel()
        if isOffer && checkPageExit {
            main.view.configuration.userContentController.removeScriptMessageHandler(
                forName: "trailExit", contentWorld: .defaultClient
            )
        }
        dismissDialog()
        removePopup()
        if let forwardSwipe { main.view.removeGestureRecognizer(forwardSwipe) }
        main.stop()
    }

    private func window(_ view: WKWebView) -> Window? {
        guard !stopped else { return nil }
        if view === main.view { return main }
        return view === popup?.view ? popup : nil
    }

    private func fail(_ window: Window) {
        guard !stopped else { return }
        if window === main, !isOffer || !main.committed {
            stop()
            // Deliver the failure after WebKit has completed its navigation decision.
            failureReport = Task { [weak self] in
                guard !Task.isCancelled, let self else { return }
                report(isOffer ? .offerFailed : .guideFailed)
            }
        } else if !window.failed {
            window.failed = true
            if window === visible { report(.forceExit) }
        }
    }

    private func updateHistoryGestures() {
        let list = main.view.backForwardList
        // A previous guide lives at about:blank. Do not expose its snapshot with an edge swipe.
        let canNavigate = !stopped && isOffer && main.committed && popup == nil
        let atGuide = list.backItem.map { !TrailResources.isPublicPage($0.url) } ?? false
        main.view.allowsBackForwardNavigationGestures = canNavigate && !atGuide
        // WebKit exposes a single switch for both directions. Preserve forward at the guide boundary.
        let needsForward = canNavigate && atGuide && list.forwardItem.map { TrailResources.isPublicPage($0.url) } == true
        if needsForward, forwardSwipe == nil {
            let swipe = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(goForward(_:)))
            swipe.edges = .right
            main.view.addGestureRecognizer(swipe)
            forwardSwipe = swipe
        }
        forwardSwipe?.isEnabled = needsForward
    }

    @objc private func goForward(_ swipe: UIScreenEdgePanGestureRecognizer) {
        guard swipe.state == .ended, !stopped, popup == nil, connection.active,
              swipe.translation(in: main.view).x < -44,
              let item = main.view.backForwardList.forwardItem, TrailResources.isPublicPage(item.url) else { return }
        main.view.goForward()
    }

    // Only the interrupted GET of the same visible document can cross a network outage.
    private func resumeIfNeeded() {
        let page = visible
        guard !stopped, connection.online, connection.active, connection.recovery > page.generation,
              let interrupted = page.interrupted else { return }
        guard !page.view.isLoading else { return }
        page.interrupted = nil
        guard page.navigation === interrupted.navigation, page.view.url == interrupted.url,
              TrailResources.isPublicPage(interrupted.url) else { return }
        page.generation = connection.recovery
        page.expectedURL = interrupted.url
        page.replay = page.view.load(URLRequest(url: interrupted.url))
        page.navigation = page.replay
    }

    func webView(_ view: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        guard isOffer, let page = window(view), let navigation else { return }
        if page === main, !page.committed, page.navigation !== navigation { return }
        restoreExit()
        page.navigation = navigation
        page.generation = connection.recovery
        page.interrupted = nil
        if page.replay !== navigation {
            page.replay = nil
            page.currentGET = page.nextGET
        }
        page.nextGET = nil
        if page === visible { dismissDialog() }
    }

    func webView(_ view: WKWebView, didReceiveServerRedirectForProvisionalNavigation navigation: WKNavigation!) {
        guard let page = window(view), navigation === page.navigation else { return }
        page.expectedURL = nil
        page.currentGET = nil
        page.nextGET = nil
    }

    func webView(_ view: WKWebView, didCommit navigation: WKNavigation!) {
        guard let page = window(view), let navigation, page.navigation === navigation,
              isOffer, let url = view.url, TrailResources.isPublicPage(url) else { return }
        view.isHidden = false
        if !page.committed {
            page.committed = true
            if page === main { report(.offerCommitted) }
        }
        if page === main { updateHistoryGestures() }
    }

    func webView(_ view: WKWebView, didFinish navigation: WKNavigation!) {
        guard let page = window(view), let navigation, page.navigation === navigation else { return }
        page.replay = nil
        page.interrupted = nil
        page.currentGET = nil
        if !isOffer {
            guard !page.committed else { return }
            page.committed = true
            view.isHidden = false
            report(.guideReady)
            return
        }
        guard let url = view.url, TrailResources.isPublicPage(url) else { return }
        webView(view, didCommit: navigation)
        if page === main, checkPageExit {
            view.evaluateJavaScript(Self.observeCloseButton, in: nil, in: .defaultClient) { _ in }
        }
        if page.failed {
            page.failed = false
            if page === visible { report(.recovered) }
        }
    }

    func webView(_ view: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        failed(view, navigation, error)
    }

    func webView(_ view: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        failed(view, navigation, error)
    }

    private func failed(_ view: WKWebView, _ navigation: WKNavigation?, _ error: Error) {
        guard let page = window(view), let navigation, page.navigation === navigation else { return }
        page.replay = nil
        let reason = error as? URLError
        if reason?.code == .cancelled {
            Task { [weak self, weak page] in
                guard let self, let page, page.navigation === navigation,
                      window(page.view) === page, !page.view.isLoading else { return }
                fail(page)
            }
            return
        }
        fail(page)
        guard !stopped, page === visible, let reason, let url = page.currentGET,
              reason.failingURL == url, view.url == url,
              [.networkConnectionLost, .notConnectedToInternet, .timedOut, .cannotConnectToHost,
               .cannotFindHost, .dnsLookupFailed].contains(reason.code) else { return }
        page.interrupted = (navigation, url)
        Task { [weak self] in self?.resumeIfNeeded() }
    }

    func webViewWebContentProcessDidTerminate(_ view: WKWebView) {
        guard let page = window(view) else { return }
        page.navigation = nil
        page.interrupted = nil
        if page === visible { dismissDialog() }
        fail(page)
    }
}

// MARK: - Navigation policy

extension TrailPageSession {
    func webView(
        _ view: WKWebView, decidePolicyFor action: WKNavigationAction, preferences: WKWebpagePreferences,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy, WKWebpagePreferences) -> Void
    ) {
        guard let page = window(view), let url = action.request.url else {
            decisionHandler(.cancel, preferences)
            return
        }
        let top = action.targetFrame?.isMainFrame == true
        let request = action.request
        let plainGET = request.httpMethod == "GET" && request.httpBody == nil && request.httpBodyStream == nil
        let tap = connection.active && visible === page && page.committed && action.sourceFrame.isMainFrame
            && action.navigationType == .linkActivated && plainGET && !action.shouldPerformDownload

        if #available(iOS 27.0, *), top, page === main, !page.committed, let current = page.navigation,
           let navigation = action.mainFrameNavigation, navigation !== current {
            decisionHandler(.cancel, preferences)
            return
        }
        if !isOffer {
            let local = !page.committed && top && action.navigationType == .other && url.absoluteString == "about:blank"
            if local { preferences.allowsContentJavaScript = false }
            decisionHandler(local ? .allow : .cancel, preferences)
            if top, tap, url.absoluteString == TrailResources.privacyURL.absoluteString {
                UIApplication.shared.open(TrailResources.privacyURL)
            }
            return
        }

        let publicPage = TrailResources.isPublicPage(url)
        if top, page === main, !publicPage,
           action.navigationType == .backForward || url.absoluteString == "about:blank" {
            decisionHandler(.cancel, preferences)
            return
        }
        if tap, action.targetFrame?.isMainFrame != false, Self.external(url) {
            decisionHandler(.cancel, preferences)
            UIApplication.shared.open(url)
            return
        }
        let blank = url.absoluteString == "about:blank" && (page === popup || !top)
        let embedded = action.targetFrame?.isMainFrame == false && ["data", "blob"].contains(url.scheme ?? "")
        guard !action.shouldPerformDownload, publicPage || blank || embedded else {
            decisionHandler(.cancel, preferences)
            if top, !page.committed { fail(page) }
            return
        }
        if top {
            preferences.allowsContentJavaScript = true
            preferences.preferredContentMode = .mobile
            page.expectedURL = url
            page.interrupted = nil
            let manual = action.navigationType == .linkActivated || action.navigationType == .reload
                || action.navigationType == .backForward
            let initial = !page.committed && action.navigationType == .other
            page.nextGET = (initial || manual) && plainGET && publicPage ? url : nil
        }

        if tap, action.targetFrame?.isMainFrame != false, publicPage,
           url.host?.lowercased() != view.url?.host?.lowercased() {
            let navigation = page.navigation
            UIApplication.shared.open(url, options: [.universalLinksOnly: true]) { [weak self, weak page] opened in
                guard !opened, let self, !stopped, let page, page === visible, page.navigation === navigation else {
                    decisionHandler(.cancel, preferences)
                    return
                }
                // No installed handler. Let WebKit continue the original request in its chosen window.
                decisionHandler(.allow, preferences)
            }
        } else {
            decisionHandler(.allow, preferences)
        }
    }

    private static func external(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), url.user == nil, url.password == nil else { return false }
        if ["tel", "sms", "mailto"].contains(scheme) { return true }
        guard scheme == "itms-apps" || TrailResources.isPublicPage(url), let host = url.host?.lowercased() else { return false }
        return host == "apps.apple.com" || host == "itunes.apple.com"
    }

    func webView(
        _ view: WKWebView, decidePolicyFor response: WKNavigationResponse,
        decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void
    ) {
        guard let page = window(view) else {
            decisionHandler(.cancel)
            return
        }
        guard response.isForMainFrame else {
            let url = response.response.url
            let allowed = url.map(TrailResources.isPublicPage) == true
                || ["data", "blob", "about"].contains(url?.scheme ?? "")
            decisionHandler(isOffer && allowed ? .allow : .cancel)
            return
        }
        guard page.navigation != nil else {
            decisionHandler(.cancel)
            return
        }
        if #available(iOS 27.0, *), let navigation = response.mainFrameNavigation {
            guard navigation === page.navigation else {
                decisionHandler(.cancel)
                return
            }
        } else if let expected = page.expectedURL, let received = response.response.url,
                  !Self.sameDocument(expected, received) {
            // Older WebKit versions provide the response URL instead of a navigation identifier.
            decisionHandler(.cancel)
            return
        }
        if !isOffer {
            decisionHandler(response.response is HTTPURLResponse ? .cancel : .allow)
            return
        }
        if response.response.url?.absoluteString == "about:blank" {
            decisionHandler(page === popup ? .allow : .cancel)
            return
        }
        guard let http = response.response as? HTTPURLResponse, let url = http.url,
              TrailResources.isPublicPage(url), response.canShowMIMEType, http.statusCode < 400,
              http.statusCode != 204, http.statusCode != 205 else {
            decisionHandler(.cancel)
            page.currentGET = nil
            fail(page)
            return
        }
        decisionHandler(.allow)
    }

    private static func sameDocument(_ expected: URL, _ received: URL) -> Bool {
        guard expected != received else { return true }
        func normalized(_ url: URL) -> URL? {
            guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
            parts.fragment = nil
            parts.scheme = parts.scheme?.lowercased()
            parts.host = parts.host?.lowercased()
            if parts.path.isEmpty { parts.path = "/" }
            return parts.url
        }
        guard let url = normalized(expected) else { return false }
        return url == normalized(received)
    }
}

// MARK: - Temporary window and permissions

extension TrailPageSession: WKUIDelegate {
    func webView(
        _ view: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
        for action: WKNavigationAction, windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        guard isOffer, connection.active, window(view) === main, main.committed, popup == nil,
              let container = view.superview, action.targetFrame == nil, !action.shouldPerformDownload,
              let url = action.request.url else { return nil }
        if action.navigationType == .linkActivated, action.sourceFrame.isMainFrame,
           action.request.httpMethod == "GET", action.request.httpBody == nil,
           action.request.httpBodyStream == nil, Self.external(url) {
            UIApplication.shared.open(url)
            return nil
        }
        guard TrailResources.isPublicPage(url) || url.absoluteString == "about:blank" else { return nil }
        restoreExit()
        dismissDialog()
        main.interrupted = nil
        main.view.accessibilityElementsHidden = true
        main.view.allowsBackForwardNavigationGestures = false
        forwardSwipe?.isEnabled = false
        let child = WKWebView(frame: container.bounds, configuration: configuration)
        child.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        child.navigationDelegate = self
        child.uiDelegate = self
        child.backgroundColor = .black
        child.accessibilityViewIsModal = true
        child.accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: "Close window") { [weak self] _ in
                self?.closePopup()
                return true
            }
        ]
        let swipe = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(returnToPage(_:)))
        swipe.edges = .left
        child.addGestureRecognizer(swipe)
        child.scrollView.panGestureRecognizer.require(toFail: swipe)
        popup = Window(child)
        container.addSubview(child)
        return child
    }

    @objc private func returnToPage(_ swipe: UIScreenEdgePanGestureRecognizer) {
        guard swipe.state == .ended, let view = swipe.view, view === popup?.view else { return }
        if swipe.translation(in: view).x > view.bounds.width * 0.22 || swipe.velocity(in: view).x > 500 {
            closePopup()
        }
    }

    func webViewDidClose(_ view: WKWebView) {
        guard isOffer, let page = window(view), page === visible else { return }
        if page === popup {
            closePopup()
        } else if main.committed {
            report(.close)
        }
    }

    private func closePopup() {
        guard popup != nil else { return }
        dismissDialog()
        removePopup()
        report(main.failed ? .forceExit : .recovered)
    }

    private func removePopup() {
        guard let child = popup else { return }
        popup = nil
        child.stop()
        child.view.removeFromSuperview()
        main.view.accessibilityElementsHidden = false
        updateHistoryGestures()
    }

    // iOS supplies its native file picker for file inputs. The guide disallows forms and capture.
    func webView(
        _ view: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
        decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void
    ) {
        guard isOffer, connection.active, let page = window(view), page === visible,
              page.committed, type == .camera, frame.isMainFrame, origin.protocol == "https",
              let url = view.url, TrailResources.isPublicPage(url), url.host?.lowercased() == origin.host.lowercased() else {
            decisionHandler(.deny)
            return
        }
        let navigation = page.navigation
        view.evaluateJavaScript("navigator.userActivation?.isActive === true", in: frame, in: .defaultClient) {
            [weak self, weak page] result in
            guard let self, !stopped, connection.active, let page, page === visible,
                  page.navigation === navigation, page.view.url == url,
                  case .success(let active) = result, active as? Bool == true else {
                decisionHandler(.deny)
                return
            }
            decisionHandler(.prompt)
        }
    }
}

// The flag can suppress the native close button only while a visible, tappable
// window.close control is present. Handle that tap here too: WebKit may ignore
// window.close for a window the app itself opened. Never run this in the guide.
extension TrailPageSession: WKScriptMessageHandler {
    private static let observeCloseButton = #"""
    (() => {
      if (window.trailExitInstalled) return;
      window.trailExitInstalled = true;
      const send = value => window.webkit.messageHandlers.trailExit.postMessage(value);
      function visibleButton() {
        for (const button of document.querySelectorAll('button[onclick]:enabled')) {
          if (!/^\s*window\.close\(\)\s*;?\s*$/.test(button.getAttribute('onclick'))) continue;
          if (!/^(close( offer)?|exit|×|x|✕)$/i.test(button.innerText.trim())) continue;
          const box = button.getBoundingClientRect();
          if (box.width < 44 || box.height < 44 || box.top < 0 || box.left < 0 ||
              box.bottom > innerHeight || box.right > innerWidth) continue;
          if (!button.checkVisibility?.({checkOpacity:true, checkVisibilityCSS:true})) continue;
          const hit = document.elementFromPoint(box.left + box.width/2, box.top + box.height/2);
          if (button.contains(hit)) return button;
        }
      }
      let available = false;
      function update() {
        const found = !document.hidden && !!visibleButton();
        if (available || found) send(found ? 'visible' : 'hidden');
        available = found;
      }
      window.addEventListener('click', event => {
        if (event.isTrusted && visibleButton()?.contains(event.target)) send('close');
      }, true);
      window.addEventListener('pagehide', () => send('hidden'));
      window.setInterval(update, 800);
      update();
    })()
    """#

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard !stopped, isOffer, checkPageExit, connection.active, connection.online,
              popup == nil, main.committed, !main.failed, !main.view.isLoading,
              message.webView === main.view, message.frameInfo.isMainFrame,
              let url = main.view.url, message.frameInfo.request.url == url,
              let signal = message.body as? String else { return }
        switch signal {
        case "close":
            report(.close)
        case "visible":
            if exitTimeout == nil { report(.pageExit(true)) }
            exitTimeout?.cancel()
            exitTimeout = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                self?.restoreExit()
            }
        default:
            restoreExit()
        }
    }

    private func restoreExit() {
        guard exitTimeout != nil else { return }
        exitTimeout?.cancel()
        exitTimeout = nil
        report(.pageExit(false))
    }
}

// MARK: - JavaScript dialogs

extension TrailPageSession: UIAdaptivePresentationControllerDelegate {
    func webView(
        _ view: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor () -> Void
    ) {
        showDialog(in: view, frame: frame, message: message, cancellable: false) { _, _ in
            completionHandler()
        }
    }

    func webView(
        _ view: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor (Bool) -> Void
    ) {
        showDialog(in: view, frame: frame, message: message) { accepted, _ in
            completionHandler(accepted)
        }
    }

    func webView(
        _ view: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
        initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor (String?) -> Void
    ) {
        showDialog(in: view, frame: frame, message: prompt, input: defaultText ?? "") { accepted, text in
            completionHandler(accepted ? text : nil)
        }
    }

    private func showDialog(in view: WKWebView, frame: WKFrameInfo, message: String,
                            cancellable: Bool = true, input: String? = nil,
                            completion: @escaping (Bool, String?) -> Void) {
        guard isOffer, window(view) === visible, visible.committed, connection.active, alert == nil,
              frame.securityOrigin.protocol == "https", let presenter = view.window?.rootViewController,
              !presenter.isBeingDismissed, presenter.presentedViewController == nil else {
            completion(false, nil)
            return
        }
        let dialog = UIAlertController(title: frame.securityOrigin.host, message: message, preferredStyle: .alert)
        if let input { dialog.addTextField { $0.text = input } }
        if cancellable {
            dialog.addAction(UIAlertAction(title: "Cancel", style: .cancel) { [weak self, weak dialog] _ in
                self?.finish(dialog, accepted: false)
            })
        }
        dialog.addAction(UIAlertAction(title: "OK", style: .default) { [weak self, weak dialog] _ in
            self?.finish(dialog, accepted: true)
        })
        alert = dialog
        answer = completion
        presenter.present(dialog, animated: true)
        dialog.presentationController?.delegate = self
        if dialog.presentingViewController == nil { finish(dialog, accepted: false) }
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        finish(presentationController.presentedViewController as? UIAlertController, accepted: false)
    }

    private func dismissDialog() {
        guard let dialog = alert else { return }
        dialog.dismiss(animated: false)
        finish(dialog, accepted: false)
    }

    private func finish(_ dialog: UIAlertController?, accepted: Bool) {
        guard let dialog, dialog === alert, let completion = answer else { return }
        answer = nil
        alert = nil
        completion(accepted, dialog.textFields?.first?.text)
    }
}
