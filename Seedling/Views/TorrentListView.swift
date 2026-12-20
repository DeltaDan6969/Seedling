import SwiftUI
import UniformTypeIdentifiers
@preconcurrency import LibTorrent

enum ListFilter: String, CaseIterable, Identifiable {
    case all = "All", downloading = "Downloading", completed = "Completed", paused = "Paused"
    var id: String { rawValue }

    func matches(_ item: TorrentItem) -> Bool {
        switch self {
        case .all: return true
        case .downloading: return !item.snap.isPaused && item.snap.progress < 1
        case .completed: return item.snap.progress >= 1
        case .paused: return item.snap.isPaused
        }
    }
}

struct TorrentListView: View {
    @EnvironmentObject var engine: TorrentEngine
    @EnvironmentObject var router: Router
    @State private var filter: ListFilter = .all
    @State private var search = ""
    @State private var showImporter = false
    @State private var showURLPrompt = false
    @State private var remoteURL = ""
    @State private var showSettings = false
    @State private var toDelete: TorrentItem?

    private var visible: [TorrentItem] {
        engine.items.filter { filter.matches($0) &&
            (search.isEmpty || $0.snap.name.localizedCaseInsensitiveContains(search)) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Filter", selection: $filter) {
                        ForEach(ListFilter.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                }

                ForEach(visible) { item in
                    NavigationLink(value: item.id) {
                        TorrentRow(item: item)
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) { toDelete = item } label: {
                            Label("Remove", systemImage: "trash")
                        }
                    }
                    .swipeActions(edge: .leading) {
                        if item.snap.isPaused {
                            Button { engine.resume(item) } label: { Label("Resume", systemImage: "play.fill") }
                                .tint(.green)
                        } else {
                            Button { engine.pause(item) } label: { Label("Pause", systemImage: "pause.fill") }
                                .tint(.orange)
                        }
                    }
                    .contextMenu { rowMenu(item) }
                }
            }
            .listStyle(.insetGrouped)
            .overlay {
                if engine.items.isEmpty {
                    ContentUnavailableView {
                        Label("No torrents yet", systemImage: "leaf")
                    } description: {
                        Text("Tap + to add a magnet link or a .torrent file. Finished downloads appear in the Files app under On My iPhone › Seedling.")
                    }
                } else if visible.isEmpty {
                    ContentUnavailableView.search
                }
            }
            .searchable(text: $search, prompt: "Search torrents")
            .navigationTitle("Seedling")
            .navigationDestination(for: String.self) { id in
                TorrentDetailView(id: id)
            }
            .safeAreaInset(edge: .bottom) { speedBar }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button { engine.resumeAll() } label: { Label("Resume all", systemImage: "play.fill") }
                        Button { engine.pauseAll() } label: { Label("Pause all", systemImage: "pause.fill") }
                        Divider()
                        Button { openFilesApp() } label: { Label("Open in Files", systemImage: "folder") }
                        Button { showSettings = true } label: { Label("Settings", systemImage: "gearshape") }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { router.addSheetPrefill = ""; router.showAddSheet = true } label: {
                            Label("Magnet link", systemImage: "link")
                        }
                        Button { showImporter = true } label: {
                            Label(".torrent file", systemImage: "doc")
                        }
                        Button { remoteURL = ""; showURLPrompt = true } label: {
                            Label(".torrent from URL", systemImage: "globe")
                        }
                    } label: {
                        Image(systemName: "plus.circle.fill").font(.title3)
                    }
                }
            }
            .sheet(isPresented: $router.showAddSheet) { AddMagnetSheet(prefill: router.addSheetPrefill) }
            .sheet(item: $router.pendingTorrent) { AddTorrentFileSheet(pending: $0) }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .fileImporter(isPresented: $showImporter,
                          allowedContentTypes: [UTType(filenameExtension: "torrent") ?? .data],
                          allowsMultipleSelection: false) { result in
                if case let .success(urls) = result, let url = urls.first {
                    router.openTorrentFile(url)
                }
            }
            .alert("Add .torrent from URL", isPresented: $showURLPrompt) {
                TextField("https://…/file.torrent", text: $remoteURL)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                Button("Cancel", role: .cancel) {}
                Button("Download") {
                    if let url = URL(string: remoteURL.trimmingCharacters(in: .whitespaces)) {
                        router.openRemoteTorrent(url)
                    }
                }
            }
            .confirmationDialog("Remove \"\(toDelete?.snap.name ?? "")\"?",
                                isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }),
                                titleVisibility: .visible) {
                Button("Remove torrent only") { if let t = toDelete { engine.remove(t, deleteFiles: false) } }
                Button("Remove and delete files", role: .destructive) {
                    if let t = toDelete { engine.remove(t, deleteFiles: true) }
                }
                Button("Cancel", role: .cancel) {}
            }
            .alert("Seedling", isPresented: Binding(get: { engine.lastError != nil },
                                                   set: { if !$0 { engine.lastError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(engine.lastError ?? "")
            }
        }
    }

    @ViewBuilder
    private func rowMenu(_ item: TorrentItem) -> some View {
        if item.snap.isPaused {
            Button { engine.resume(item) } label: { Label("Resume", systemImage: "play.fill") }
        } else {
            Button { engine.pause(item) } label: { Label("Pause", systemImage: "pause.fill") }
        }
        Button { UIPasteboard.general.string = item.snap.magnetLink } label: {
            Label("Copy magnet link", systemImage: "doc.on.doc")
        }
        Button { openFilesApp(engine.contentURL(for: item)) } label: {
            Label("Show in Files", systemImage: "folder")
        }
        Button(role: .destructive) { toDelete = item } label: { Label("Remove…", systemImage: "trash") }
    }

    private var speedBar: some View {
        HStack(spacing: 20) {
            Label(Fmt.rate(engine.totalDownRate), systemImage: "arrow.down")
                .foregroundStyle(.green)
            Label(Fmt.rate(engine.totalUpRate), systemImage: "arrow.up")
                .foregroundStyle(.blue)
            Spacer()
            Text("\(engine.items.count) torrent\(engine.items.count == 1 ? "" : "s")")
                .foregroundStyle(.secondary)
        }
        .font(.footnote.monospacedDigit())
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(.bar)
    }
}

/// Opens the Files app at a folder inside Seedling's Documents.
@MainActor
func openFilesApp(_ url: URL = TorrentEngine.downloadsURL) {
    var target = url
    var isDir: ObjCBool = false
    if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue {
        target = url.deletingLastPathComponent()
    }
    let path = target.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? target.path
    if let files = URL(string: "shareddocuments://\(path)") {
        UIApplication.shared.open(files)
    }
}
