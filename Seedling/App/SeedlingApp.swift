import SwiftUI
import UserNotifications
@preconcurrency import LibTorrent

@main
struct SeedlingApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var engine = TorrentEngine.shared
    @StateObject private var prefs = Preferences.shared
    @StateObject private var router = Router()

    var body: some Scene {
        WindowGroup {
            TorrentListView()
                .environmentObject(engine)
                .environmentObject(prefs)
                .environmentObject(router)
                .onOpenURL { router.handle($0) }
                .task {
                    _ = try? await UNUserNotificationCenter.current()
                        .requestAuthorization(options: [.alert, .sound, .badge])
                }
        }
    }
}

/// Shows "download complete" banners even while the app is open.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}

/// Routes incoming magnet links / .torrent files to the right sheet.
@MainActor
final class Router: ObservableObject {
    /// A parsed .torrent waiting for the user to pick files.
    @Published var pendingTorrent: PendingTorrent?
    @Published var showAddSheet = false
    @Published var addSheetPrefill = ""

    func handle(_ url: URL) {
        if url.scheme?.lowercased() == "magnet" {
            TorrentEngine.shared.addMagnet(url.absoluteString)
        } else if url.isFileURL, url.pathExtension.lowercased() == "torrent" {
            openTorrentFile(url)
        }
    }

    func openTorrentFile(_ url: URL) {
        if let file = TorrentEngine.shared.loadTorrentFile(at: url) {
            pendingTorrent = PendingTorrent(file: file)
        }
    }

    func openRemoteTorrent(_ url: URL) {
        Task {
            if let file = await TorrentEngine.shared.loadTorrentFile(from: url) {
                pendingTorrent = PendingTorrent(file: file)
            }
        }
    }
}

struct PendingTorrent: Identifiable {
    let id = UUID()
    let file: TorrentFile
}

enum Fmt {
    static func bytes<T: BinaryInteger>(_ v: T) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(v), countStyle: .file)
    }

    static func rate(_ v: UInt64) -> String {
        v == 0 ? "0 KB/s" : bytes(v) + "/s"
    }

    static func eta(_ seconds: Double?) -> String {
        guard let s = seconds, s.isFinite, s < 60 * 60 * 24 * 365 else { return "∞" }
        let f = DateComponentsFormatter()
        f.allowedUnits = s >= 3600 ? [.day, .hour, .minute] : [.minute, .second]
        f.unitsStyle = .abbreviated
        f.maximumUnitCount = 2
        return f.string(from: s) ?? "∞"
    }

    static func percent(_ p: Double) -> String {
        String(format: "%.1f%%", min(max(p, 0), 1) * 100)
    }
}
