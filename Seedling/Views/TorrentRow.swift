import SwiftUI
@preconcurrency import LibTorrent

struct TorrentRow: View {
    let item: TorrentItem
    private var s: TorrentHandle.Snapshot { item.snap }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(s.name.isEmpty ? "Fetching name…" : s.name)
                .font(.subheadline.weight(.semibold))
                .lineLimit(2)

            ProgressView(value: min(max(s.progress, 0), 1))
                .tint(tint)

            HStack(spacing: 6) {
                Image(systemName: icon).foregroundStyle(tint)
                Text(item.statusText)
                Text("·")
                Text("\(Fmt.bytes(s.totalWantedDone)) of \(Fmt.bytes(s.totalWanted))")
                Spacer(minLength: 0)
                Text(Fmt.percent(s.progress)).monospacedDigit()
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            if !s.isPaused && (s.state == .downloading || s.state == .seeding || s.state == .downloadingMetadata) {
                HStack(spacing: 12) {
                    Label(Fmt.rate(s.downloadRate), systemImage: "arrow.down")
                    Label(Fmt.rate(s.uploadRate), systemImage: "arrow.up")
                    Label("\(s.numberOfSeeds)/\(s.numberOfPeers)", systemImage: "person.2")
                    Spacer(minLength: 0)
                    if s.state == .downloading {
                        Text("ETA \(Fmt.eta(item.etaSeconds))")
                    }
                }
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    private var tint: Color {
        if s.isPaused { return .gray }
        switch s.state {
        case .seeding, .finished: return .blue
        case .storageError: return .red
        case .checkingFiles, .checkingResumeData, .downloadingMetadata: return .orange
        default: return .green
        }
    }

    private var icon: String {
        if s.isPaused { return "pause.circle.fill" }
        switch s.state {
        case .seeding: return "arrow.up.circle.fill"
        case .finished: return "checkmark.circle.fill"
        case .storageError: return "exclamationmark.triangle.fill"
        case .checkingFiles, .checkingResumeData, .downloadingMetadata: return "hourglass.circle.fill"
        default: return "arrow.down.circle.fill"
        }
    }
}
