import SwiftUI
@preconcurrency import LibTorrent

struct AddMagnetSheet: View {
    @EnvironmentObject var engine: TorrentEngine
    @Environment(\.dismiss) private var dismiss
    @State private var text: String

    init(prefill: String) { _text = State(initialValue: prefill) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("magnet:?xt=urn:btih:…", text: $text, axis: .vertical)
                        .lineLimit(3...8)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.footnote.monospaced())
                    PasteButton(payloadType: String.self) { strings in
                        if let s = strings.first { text = s }
                    }
                } footer: {
                    Text("Tip: tapping a magnet link in Safari opens Seedling and adds it automatically.")
                }
            }
            .navigationTitle("Add magnet link")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        if engine.addMagnet(text) { dismiss() }
                    }
                    .disabled(!text.lowercased().contains("magnet:"))
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Shown after opening a .torrent: pick which files to download.
struct AddTorrentFileSheet: View {
    @EnvironmentObject var engine: TorrentEngine
    @Environment(\.dismiss) private var dismiss
    let pending: PendingTorrent
    @State private var selected: Set<Int>
    private let files: [FileEntry]

    init(pending: PendingTorrent) {
        self.pending = pending
        let files = pending.file.files
        self.files = files
        _selected = State(initialValue: Set(files.map { Int($0.index) }))
    }

    private var selectedSize: UInt64 {
        files.filter { selected.contains(Int($0.index)) }.reduce(0) { $0 + $1.size }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Name", value: pending.file.name)
                    LabeledContent("Files", value: "\(files.count)")
                    LabeledContent("Selected", value: Fmt.bytes(selectedSize))
                }
                Section {
                    ForEach(files, id: \.index) { file in
                        let idx = Int(file.index)
                        Button {
                            if selected.contains(idx) { selected.remove(idx) } else { selected.insert(idx) }
                        } label: {
                            HStack {
                                Image(systemName: selected.contains(idx) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(selected.contains(idx) ? Color.accentColor : .secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(file.name).font(.subheadline).lineLimit(2)
                                    Text(Fmt.bytes(file.size)).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .tint(.primary)
                    }
                } header: {
                    HStack {
                        Text("Files")
                        Spacer()
                        Button(selected.count == files.count ? "Select none" : "Select all") {
                            selected = selected.count == files.count ? [] : Set(files.map { Int($0.index) })
                        }
                        .font(.caption)
                        .textCase(nil)
                    }
                }
            }
            .navigationTitle("Add torrent")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Download") {
                        for f in files {
                            let idx = Int(f.index)
                            pending.file.setFilePriority(selected.contains(idx) ? .defaultPriority : .dontDownload,
                                                         at: idx)
                        }
                        if engine.add(pending.file) { dismiss() }
                    }
                    .disabled(selected.isEmpty)
                }
            }
        }
    }
}
