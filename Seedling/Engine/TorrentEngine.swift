import Combine
import Foundation
@preconcurrency import LibTorrent
import UIKit
import UserNotifications

/// One row in the UI: a handle plus a frozen snapshot of its status.
struct TorrentItem: Identifiable {
    let id: String
    let handle: TorrentHandle
    let snap: TorrentHandle.Snapshot
}

/// Wraps the libtorrent session and publishes torrent status once a second.
@MainActor
final class TorrentEngine: ObservableObject {
    static let shared = TorrentEngine()

    @Published private(set) var items: [TorrentItem] = []
    @Published private(set) var totalDownRate: UInt64 = 0
    @Published private(set) var totalUpRate: UInt64 = 0
    @Published var lastError: String?

    /// Documents/ is what the Files app shows under "On My iPhone > Seedling".
    nonisolated static let downloadsURL: URL =
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]

    /// Engine state lives in Application Support so it doesn't clutter the Files app.
    nonisolated static let configURL: URL = {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("engine", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    private let session: Session
    private let hasCABundle: Bool
    private let pollQueue = DispatchQueue(label: "seedling.poll", qos: .utility)
    private var timer: Timer?
    private var lastStates: [String: TorrentHandle.State] = [:]
    private var prefsCancellable: AnyCancellable?

    private init() {
        if let ca = Bundle.main.path(forResource: "cacert", ofType: "pem") {
            setenv("SSL_CERT_FILE", ca, 1)
            hasCABundle = true
        } else {
            hasCABundle = false
        }

        let settings = Preferences.shared.makeSessionSettings(hasCABundle: hasCABundle)
        session = Session(Self.downloadsURL,
                          torrentsPath: Self.configURL,
                          fastResumePath: Self.configURL,
                          settings: settings,
                          storages: [:])

        // Re-apply settings when the user changes them (debounced).
        prefsCancellable = Preferences.shared.objectWillChange
            .debounce(for: .seconds(1), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.applySettings() }
            }

        startPolling()
    }

    // MARK: - Adding

    @discardableResult
    func addMagnet(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.lowercased().hasPrefix("magnet:"),
              let url = URL(string: trimmed),
              let magnet = MagnetURI(with: url)
        else {
            lastError = "That doesn't look like a magnet link."
            return false
        }
        return add(magnet)
    }

    /// Reads a .torrent from disk (copying it first if it's security-scoped).
    func loadTorrentFile(at url: URL) -> TorrentFile? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), let file = TorrentFile(with: data) else {
            lastError = "Couldn't read that .torrent file."
            return nil
        }
        return file
    }

    func loadTorrentFile(from remote: URL) async -> TorrentFile? {
        do {
            return try await TorrentFile.download(from: remote)
        } catch {
            lastError = "Couldn't download the .torrent: \(error.localizedDescription)"
            return nil
        }
    }

    @discardableResult
    func add(_ downloadable: Downloadable) -> Bool {
        if exists(downloadable.infoHashes) {
            lastError = "This torrent is already in your list."
            return false
        }
        guard let handle = session.addTorrent(downloadable) else {
            lastError = "Couldn't add the torrent."
            return false
        }
        if Preferences.shared.sequentialByDefault {
            handle.setSequentialDownload(true)
        }
        refreshNow()
        return true
    }

    func exists(_ hashes: TorrentHashes) -> Bool {
        session.torrentsMap[hashes] != nil
    }

    // MARK: - Controls

    func pause(_ item: TorrentItem) { item.handle.pause(); refreshNow() }
    func resume(_ item: TorrentItem) { item.handle.resume(); refreshNow() }

    func pauseAll() { session.torrents.forEach { $0.pause() }; refreshNow() }
    func resumeAll() { session.torrents.forEach { $0.resume() }; refreshNow() }

    func remove(_ item: TorrentItem, deleteFiles: Bool) {
        session.removeTorrent(item.handle, deleteFiles: deleteFiles)
        items.removeAll { $0.id == item.id }
        lastStates[item.id] = nil
    }

    func setSequential(_ item: TorrentItem, _ on: Bool) { item.handle.setSequentialDownload(on); refreshNow() }
    func recheck(_ item: TorrentItem) { item.handle.rehash(); refreshNow() }
    func reannounce(_ item: TorrentItem) { item.handle.forceReannounce() }
    func addTracker(_ item: TorrentItem, url: String) { item.handle.addTracker(url); refreshNow() }

    func setFile(_ item: TorrentItem, index: Int, download: Bool) {
        item.handle.setFilePriority(download ? .defaultPriority : .dontDownload, at: index)
        refreshNow()
    }

    func setAllFiles(_ item: TorrentItem, download: Bool) {
        item.handle.setAllFilesPriority(download ? .defaultPriority : .dontDownload)
        refreshNow()
    }

    func applySettings() {
        session.settings = Preferences.shared.makeSessionSettings(hasCABundle: hasCABundle)
    }

    /// Folder (or single file) of a torrent inside Documents.
    func contentURL(for item: TorrentItem) -> URL {
        let base = item.snap.downloadPath ?? Self.downloadsURL
        return base.appendingPathComponent(item.snap.name)
    }

    // MARK: - Polling

    private func startPolling() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshNow() }
        }
        refreshNow()
    }

    func refreshNow() {
        let session = self.session
        pollQueue.async {
            let handles = session.torrents
            var fresh: [TorrentItem] = []
            fresh.reserveCapacity(handles.count)
            for handle in handles {
                handle.updateSnapshot()
                let snap = handle.snapshot
                guard snap.isValid else { continue }
                fresh.append(TorrentItem(id: Self.hexID(handle.infoHashes), handle: handle, snap: snap))
            }
            fresh.sort { ($0.snap.addedDate ?? .distantPast) > ($1.snap.addedDate ?? .distantPast) }
            Task { @MainActor [weak self] in self?.publish(fresh) }
        }
    }

    private func publish(_ fresh: [TorrentItem]) {
        items = fresh
        totalDownRate = fresh.reduce(0) { $0 + $1.snap.downloadRate }
        totalUpRate = fresh.reduce(0) { $0 + $1.snap.uploadRate }

        for item in fresh {
            let new = item.snap.state
            if let old = lastStates[item.id],
               old == .downloading || old == .downloadingMetadata,
               new == .finished || new == .seeding {
                didFinish(item)
            }
            lastStates[item.id] = new
        }
        BackgroundKeeper.shared.update(needed: Preferences.shared.backgroundDownloads && fresh.contains { $0.isActiveDownload })
    }

    private func didFinish(_ item: TorrentItem) {
        if Preferences.shared.stopSeedingWhenDone { item.handle.pause() }
        guard Preferences.shared.notifyOnFinish else { return }
        let content = UNMutableNotificationContent()
        content.title = "Download complete"
        content.body = item.snap.name
        content.sound = .default
        let request = UNNotificationRequest(identifier: item.id, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    nonisolated private static func hexID(_ hashes: TorrentHashes) -> String {
        hashes.best.map { String(format: "%02x", $0) }.joined()
    }
}

extension TorrentItem {
    var isActiveDownload: Bool {
        !snap.isPaused && (snap.state == .downloading || snap.state == .downloadingMetadata || snap.state == .checkingFiles)
    }

    var etaSeconds: Double? {
        let remaining = Double(snap.totalWanted) - Double(snap.totalWantedDone)
        guard snap.downloadRate > 0, remaining > 0 else { return nil }
        return remaining / Double(snap.downloadRate)
    }

    var statusText: String {
        if snap.isPaused { return snap.progress >= 1 ? "Completed" : "Paused" }
        switch snap.state {
        case .checkingFiles: return "Checking files"
        case .downloadingMetadata: return "Fetching metadata"
        case .downloading: return "Downloading"
        case .finished: return "Completed"
        case .seeding: return "Seeding"
        case .checkingResumeData: return "Resuming"
        case .paused: return "Paused"
        case .storageError: return "Storage error"
        @unknown default: return "Unknown"
        }
    }
}
