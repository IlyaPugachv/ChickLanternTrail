import Foundation

nonisolated enum TrailOpening: Sendable {
    case available(TrailCatalog, TrailProgress)
    case unavailableCatalog
    case inaccessibleSave
    case unsupportedVersion
    case damaged(TrailCatalog)
}

/// There is one owner of disk operations. Its synchronous I/O deliberately
/// runs in the archive actor, outside the UI actor. No detached write can
/// race another write or the replacement of the save during a reset.
actor TrailArchive {
    private nonisolated struct Header: Codable, Hashable, Sendable {
        let schemaVersion: Int
        let catalogVersion: Int?
    }

    private var persistedRevision: Int?
    private var opening: UUID?

    func open() async -> TrailOpening {
        let token = UUID()
        opening = token
        // Catalogue validation is independent of the user document. Use
        // structured concurrency so that cancelling a launch leaves no work
        // which can later replace the live session.
        async let bundled = Self.loadCatalog()
        let document: Data?
        do {
            document = try readDocument()
        } catch {
            return .inaccessibleSave
        }
        guard let catalog = await bundled else { return .unavailableCatalog }
        guard opening == token, !Task.isCancelled else { return .inaccessibleSave }
        opening = nil
        guard let bytes = document else {
            let initial = TrailProgress()
            persistedRevision = initial.revision
            return .available(catalog, initial)
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        do {
            let header = try decoder.decode(Header.self, from: bytes)
            guard header.schemaVersion == TrailProgress.version else {
                return .unsupportedVersion
            }
            guard let version = header.catalogVersion else {
                return .damaged(catalog)
            }
            guard version == catalog.schema else {
                return .unsupportedVersion
            }
            let state = try decoder.decode(TrailProgress.self, from: bytes)
            guard TrailRestoration(state: state, catalog: catalog).isValid else {
                return .damaged(catalog)
            }
            persistedRevision = state.revision
            return .available(catalog, state)
        } catch {
            return .damaged(catalog)
        }
    }

    func write(_ state: TrailProgress, replacingDamagedFile: Bool = false) throws {
        opening = nil
        if let latest = persistedRevision, !replacingDamagedFile {
            guard state.revision > latest else {
                throw CocoaError(.fileWriteUnknown)
            }
        }

        let destination = try saveURL()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        let data = try encoder.encode(state)
        try data.write(
            to: destination,
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        )
        persistedRevision = state.revision
    }

    private func saveURL() throws -> URL {
        let directory = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        return directory.appendingPathComponent("ChickLanternTrail.json", isDirectory: false)
    }

    private func readDocument() throws -> Data? {
        let location = try saveURL()
        if let data = try readIfPresent(at: location) { return data }

        // Adopt an existing farm once, without overwriting a newer save.
        let legacy = location.deletingLastPathComponent().appendingPathComponent("HenYardTrail.json")
        guard let data = try readIfPresent(at: legacy) else { return nil }
        try FileManager.default.moveItem(at: legacy, to: location)
        return data
    }

    private func readIfPresent(at location: URL) throws -> Data? {
        do {
            return try Data(contentsOf: location)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            // File existence checks also return false for some permission
            // errors. Only an explicit no-such-file read starts a new farm.
            return nil
        }
    }

    private nonisolated static func loadCatalog() -> TrailCatalog? {
        guard let url = Bundle.main.url(forResource: "yards", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let catalog = try? JSONDecoder().decode(TrailCatalog.self, from: data),
              catalog.isValid() else {
            return nil
        }
        return catalog
    }
}
