import QuickLook
import SwiftUI
@preconcurrency import LibTorrent

struct TorrentDetailView: View {
    @EnvironmentObject var engine: TorrentEngine
    @Environment(\.dismiss) private var dismiss
    let id: String
    @State private var tab = 0
    @State private var previewURL: URL?
    @State private var showAddTracker = false
    @State private var newTracker = ""
    @State private var confirmRemove = false

    private var item: TorrentItem? { engine.items.first { $0.id == id } }

    var body: some View {
        Group {
            if let item {
                content(item)
            } else {
                ContentUnavailableView("Torrent removed", systemImage: "leaf")
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .quickLookPreview($previewURL)
    }

    @ViewBuilder
    private func content(_ item: TorrentItem) -> some View {
        let s = item.snap
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(s.name).font(.headline)
                    ProgressView(value: min(max(s.progress, 0), 1))
                    HStack {
                        Text(item.statusText)
                        Spacer()
                        Text(Fmt.percent(s.progress)).monospacedDigit()
                    }
                    .font(.caption).foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)

                HStack {
                    controlButton(s.isPaused ? "Resume" : "Pause",
                                  icon: s.isPaused ? "play.fill" : "pause.fill") {
                        s.isPaused ? engine.resume(item) : engine.pause(item)
                    }
                    controlButton("Files app", icon: "folder") { openFilesApp(engine.contentURL(for: item)) }
                    controlButton("Remove", icon: "trash", role: .destructive) { confirmRemove = true }
                }
                .buttonStyle(.borderless)
            }

            Picker("Section", selection: $tab) {
                Text("Info").tag(0)
                Text("Files").tag(1)
                Text("Trackers").tag(2)
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())

            switch tab {
            case 1: filesSection(item)
            case 2: trackersSection(item)
            default: infoSection(item)
            }
        }
        .listStyle(.insetGrouped)
        .alert("Add tracker", isPresented: $showAddTracker) {
            TextField("udp://tracker.example.org:1337/announce", text: $newTracker)
                .textInputAutocapitalization(.never)
                .keyboardType(.URL)
            Button("Cancel", role: .cancel) {}
            Button("Add") {
                let t = newTracker.trimmingCharacters(in: .whitespaces)
                if !t.isEmpty { engine.addTracker(item, url: t) }
            }
        }
        .confirmationDialog("Remove this torrent?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove torrent only") { engine.remove(item, deleteFiles: false); dismiss() }
            Button("Remove and delete files", role: .destructive) { engine.remove(item, deleteFiles: true); dismiss() }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func controlButton(_ title: String, icon: String, role: ButtonRole? = nil,
                               action: @escaping () -> Void) -> some View {
        Button(role: role, action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.title3)
                Text(title).font(.caption2)
            }
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: Info

    @ViewBuilder
    private func infoSection(_ item: TorrentItem) -> some View {
        let s = item.snap
        Section("Transfer") {
            LabeledContent("Download speed", value: Fmt.rate(s.downloadRate))
            LabeledContent("Upload speed", value: Fmt.rate(s.uploadRate))
            LabeledContent("Time left", value: s.progress >= 1 ? "Done" : Fmt.eta(item.etaSeconds))
            LabeledContent("Seeds", value: "\(s.numberOfSeeds) (\(s.numberOfTotalSeeds))")
            LabeledContent("Peers", value: "\(s.numberOfPeers) (\(s.numberOfTotalPeers))")
        }
        Section("Size") {
            LabeledContent("Selected", value: Fmt.bytes(s.totalWanted))
            LabeledContent("Done", value: Fmt.bytes(s.totalWantedDone))
            LabeledContent("Total size", value: Fmt.bytes(s.total))
            LabeledContent("Downloaded", value: Fmt.bytes(s.totalDownload))
            LabeledContent("Uploaded", value: Fmt.bytes(s.totalUpload))
            LabeledContent("Ratio", value: s.totalDownload > 0
                ? String(format: "%.2f", Double(s.totalUpload) / Double(s.totalDownload)) : "—")
        }
        Section("Options") {
            Toggle("Sequential download", isOn: Binding(
                get: { s.isSequential },
                set: { engine.setSequential(item, $0) }))
            Button("Force re-check") { engine.recheck(item) }
            Button("Re-announce to trackers") { engine.reannounce(item) }
            Button("Copy magnet link") { UIPasteboard.general.string = s.magnetLink }
        }
        Section("About") {
            if let added = s.addedDate {
                LabeledContent("Added", value: added.formatted(date: .abbreviated, time: .shortened))
            }
            if let created = s.creationDate {
                LabeledContent("Created", value: created.formatted(date: .abbreviated, time: .omitted))
            }
            if let creator = s.creator, !creator.isEmpty { LabeledContent("Created by", value: creator) }
            if let comment = s.comment, !comment.isEmpty { LabeledContent("Comment", value: comment) }
            LabeledContent("Saved to", value: "Files › On My iPhone › Seedling")
            LabeledContent("Hash") {
                Text(item.id).font(.caption.monospaced()).textSelection(.enabled).lineLimit(1)
            }
        }
    }

    // MARK: Files

    @ViewBuilder
    private func filesSection(_ item: TorrentItem) -> some View {
        let files = item.snap.files
        Section {
            if files.isEmpty {
                Text("Waiting for metadata…").foregroundStyle(.secondary)
            }
            ForEach(files, id: \.index) { file in
                fileRow(item, file)
            }
        } header: {
            if !files.isEmpty {
                HStack {
                    Text("\(files.count) file\(files.count == 1 ? "" : "s")")
                    Spacer()
                    Button("All") { engine.setAllFiles(item, download: true) }
                    Button("None") { engine.setAllFiles(item, download: false) }
                }
                .font(.caption)
                .textCase(nil)
            }
        }
    }

    private func fileRow(_ item: TorrentItem, _ file: FileEntry) -> some View {
        let wanted = file.priority != .dontDownload
        let progress = file.size > 0 ? Double(file.downloaded) / Double(file.size) : 0
        let base = item.snap.downloadPath ?? TorrentEngine.downloadsURL
        let url = base.appendingPathComponent(file.path)
        let done = progress >= 1

        return HStack(spacing: 12) {
            Button {
                engine.setFile(item, index: Int(file.index), download: !wanted)
            } label: {
                Image(systemName: wanted ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(wanted ? Color.accentColor : .secondary)
            }
            .buttonStyle(.borderless)

            VStack(alignment: .leading, spacing: 4) {
                Text(file.name).font(.subheadline).lineLimit(2)
                ProgressView(value: min(max(progress, 0), 1)).tint(done ? .blue : .green)
                Text("\(Fmt.bytes(file.downloaded)) of \(Fmt.bytes(file.size))")
                    .font(.caption2).foregroundStyle(.secondary)
            }

            if done {
                Menu {
                    Button { previewURL = url } label: { Label("Open", systemImage: "eye") }
                    ShareLink(item: url) { Label("Share", systemImage: "square.and.arrow.up") }
                    Button { openFilesApp(url) } label: { Label("Show in Files", systemImage: "folder") }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title3)
                }
            }
        }
    }

    // MARK: Trackers

    @ViewBuilder
    private func trackersSection(_ item: TorrentItem) -> some View {
        Section {
            ForEach(Array(item.snap.trackers.enumerated()), id: \.offset) { _, tracker in
                VStack(alignment: .leading, spacing: 3) {
                    Text(tracker.trackerUrl).font(.footnote).lineLimit(2)
                    HStack(spacing: 10) {
                        Text("Seeds \(tracker.seeds)")
                        Text("Peers \(tracker.peers)")
                        Text("Leechers \(tracker.leeches)")
                    }
                    .font(.caption2).foregroundStyle(.secondary)
                    if let msg = tracker.message, !msg.isEmpty {
                        Text(msg).font(.caption2).foregroundStyle(.orange)
                    }
                }
            }
            Button {
                newTracker = ""
                showAddTracker = true
            } label: {
                Label("Add tracker", systemImage: "plus")
            }
        } header: {
            Text("\(item.snap.trackers.count) tracker\(item.snap.trackers.count == 1 ? "" : "s")")
        }
    }
}
