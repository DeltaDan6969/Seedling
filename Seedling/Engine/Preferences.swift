import Foundation
@preconcurrency import LibTorrent

/// User settings, stored in UserDefaults.
final class Preferences: ObservableObject {
    static let shared = Preferences()
    private let d = UserDefaults.standard

    // Speed limits in KB/s, 0 = unlimited
    @Published var maxDownloadKBps: Int { didSet { d.set(maxDownloadKBps, forKey: "maxDownloadKBps") } }
    @Published var maxUploadKBps: Int { didSet { d.set(maxUploadKBps, forKey: "maxUploadKBps") } }

    // Queue
    @Published var maxActive: Int { didSet { d.set(maxActive, forKey: "maxActive") } }
    @Published var maxDownloading: Int { didSet { d.set(maxDownloading, forKey: "maxDownloading") } }
    @Published var maxSeeding: Int { didSet { d.set(maxSeeding, forKey: "maxSeeding") } }

    // Connections: how many peers and seeds to talk to at once, across all downloads
    @Published var maxConnections: Int { didSet { d.set(maxConnections, forKey: "maxConnections") } }

    // Network
    @Published var dht: Bool { didSet { d.set(dht, forKey: "dht") } }
    @Published var lsd: Bool { didSet { d.set(lsd, forKey: "lsd") } }
    @Published var utp: Bool { didSet { d.set(utp, forKey: "utp") } }
    @Published var upnp: Bool { didSet { d.set(upnp, forKey: "upnp") } }
    @Published var natpmp: Bool { didSet { d.set(natpmp, forKey: "natpmp") } }
    @Published var port: Int { didSet { d.set(port, forKey: "port") } }
    /// 0 = enabled, 1 = forced, 2 = disabled
    @Published var encryption: Int { didSet { d.set(encryption, forKey: "encryption") } }

    // Behaviour
    @Published var backgroundDownloads: Bool { didSet { d.set(backgroundDownloads, forKey: "backgroundDownloads") } }
    @Published var notifyOnFinish: Bool { didSet { d.set(notifyOnFinish, forKey: "notifyOnFinish") } }
    @Published var stopSeedingWhenDone: Bool { didSet { d.set(stopSeedingWhenDone, forKey: "stopSeedingWhenDone") } }
    @Published var sequentialByDefault: Bool { didSet { d.set(sequentialByDefault, forKey: "sequentialByDefault") } }

    private init() {
        d.register(defaults: [
            "maxDownloadKBps": 0, "maxUploadKBps": 0,
            "maxActive": 6, "maxDownloading": 4, "maxSeeding": 4, "maxConnections": 200,
            "dht": true, "lsd": true, "utp": true, "upnp": true, "natpmp": true,
            "port": 6881, "encryption": 0,
            "backgroundDownloads": true, "notifyOnFinish": true,
            "stopSeedingWhenDone": false, "sequentialByDefault": false,
        ])
        maxDownloadKBps = d.integer(forKey: "maxDownloadKBps")
        maxUploadKBps = d.integer(forKey: "maxUploadKBps")
        maxActive = d.integer(forKey: "maxActive")
        maxDownloading = d.integer(forKey: "maxDownloading")
        maxSeeding = d.integer(forKey: "maxSeeding")
        maxConnections = d.integer(forKey: "maxConnections")
        dht = d.bool(forKey: "dht")
        lsd = d.bool(forKey: "lsd")
        utp = d.bool(forKey: "utp")
        upnp = d.bool(forKey: "upnp")
        natpmp = d.bool(forKey: "natpmp")
        port = d.integer(forKey: "port")
        encryption = d.integer(forKey: "encryption")
        backgroundDownloads = d.bool(forKey: "backgroundDownloads")
        notifyOnFinish = d.bool(forKey: "notifyOnFinish")
        stopSeedingWhenDone = d.bool(forKey: "stopSeedingWhenDone")
        sequentialByDefault = d.bool(forKey: "sequentialByDefault")
    }

    /// Builds the libtorrent session settings. Every field is set explicitly because the
    /// wrapper's defaults are zero/nil (which would mean "0 active torrents" and crash on nil strings).
    func makeSessionSettings(hasCABundle: Bool) -> Session.Settings {
        let s = Session.Settings()
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        s.agentName = "Seedling/\(version)"
        s.peerFingerprint = "-SD1000-"
        s.preallocateStorage = false

        // libtorrent treats -1 as "no limit" for queue sizes
        s.maxActiveTorrents = maxActive == 0 ? -1 : maxActive
        s.maxDownloadingTorrents = maxDownloading == 0 ? -1 : maxDownloading
        s.maxUploadingTorrents = maxSeeding == 0 ? -1 : maxSeeding
        // libtorrent's own default is 200; more lets a busy download reach more peers and seeds.
        s.maxConnections = min(max(maxConnections, 20), 1000)

        s.maxDownloadSpeed = UInt(max(0, maxDownloadKBps) * 1024)
        s.maxUploadSpeed = UInt(max(0, maxUploadKBps) * 1024)

        s.isDhtEnabled = dht
        s.isLsdEnabled = lsd
        s.isUtpEnabled = utp
        s.isUpnpEnabled = upnp
        s.isNatEnabled = natpmp

        switch encryption {
        case 1: s.encryptionPolicy = .forced
        case 2: s.encryptionPolicy = .disabled
        default: s.encryptionPolicy = .enabled
        }
        s.validateHttpsTrackers = hasCABundle

        let p = (1024...65535).contains(port) ? port : 6881
        s.port = p
        s.portBindRetries = 10
        s.listenInterfaces = "0.0.0.0:\(p),[::]:\(p)"
        s.outgoingInterfaces = ""

        s.proxyType = Session.Settings.ProxyType.none
        s.proxyHostname = ""
        s.proxyHostPort = 0
        s.proxyAuthRequired = false
        s.proxyUsername = ""
        s.proxyPassword = ""
        s.proxyPeerConnections = false
        return s
    }
}
