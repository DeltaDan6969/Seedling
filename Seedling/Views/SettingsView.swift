import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var prefs: Preferences
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Keep downloading in background", isOn: $prefs.backgroundDownloads)
                    Toggle("Notify when a download finishes", isOn: $prefs.notifyOnFinish)
                    Toggle("Stop seeding when finished", isOn: $prefs.stopSeedingWhenDone)
                    Toggle("Sequential download by default", isOn: $prefs.sequentialByDefault)
                } header: {
                    Text("Behaviour")
                } footer: {
                    Text("Sequential download fetches files in order, so videos can start playing in VLC before they finish.")
                }

                Section {
                    limitRow("Download limit", value: $prefs.maxDownloadKBps)
                    limitRow("Upload limit", value: $prefs.maxUploadKBps)
                } header: {
                    Text("Speed (KB/s)")
                } footer: {
                    Text("0 means unlimited.")
                }

                Section {
                    Stepper("Active torrents: \(label(prefs.maxActive))", value: $prefs.maxActive, in: 0...50)
                    Stepper("Downloading at once: \(label(prefs.maxDownloading))", value: $prefs.maxDownloading, in: 0...50)
                    Stepper("Seeding at once: \(label(prefs.maxSeeding))", value: $prefs.maxSeeding, in: 0...50)
                } header: {
                    Text("Queue")
                } footer: {
                    Text("0 means no limit.")
                }

                Section {
                    Stepper("Peers and seeds at once: \(prefs.maxConnections)", value: $prefs.maxConnections, in: 50...1000, step: 50)
                } header: {
                    Text("Connections")
                } footer: {
                    Text("How many peers and seeds Seedling connects to at once, across all downloads. More can speed up a busy download, but uses more battery and data. It can't add peers that aren't there: a download with few seeds stays slow.")
                }

                Section("Network") {
                    Toggle("DHT (find peers without trackers)", isOn: $prefs.dht)
                    Toggle("Local peer discovery", isOn: $prefs.lsd)
                    Toggle("µTP", isOn: $prefs.utp)
                    Toggle("UPnP port mapping", isOn: $prefs.upnp)
                    Toggle("NAT-PMP port mapping", isOn: $prefs.natpmp)
                    LabeledContent("Listening port") {
                        TextField("6881", value: $prefs.port, format: .number.grouping(.never))
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 100)
                    }
                    Picker("Encryption", selection: $prefs.encryption) {
                        Text("Enabled").tag(0)
                        Text("Forced").tag(1)
                        Text("Disabled").tag(2)
                    }
                }

                Section("Storage") {
                    Button {
                        openFilesApp()
                    } label: {
                        Label("Open downloads in Files", systemImage: "folder")
                    }
                    LabeledContent("Free space", value: freeSpace)
                }

                Section {
                    LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
                } footer: {
                    Text("Only download content you have the right to download and share.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private func label(_ v: Int) -> String { v == 0 ? "∞" : "\(v)" }

    private func limitRow(_ title: String, value: Binding<Int>) -> some View {
        LabeledContent(title) {
            TextField("0", value: value, format: .number.grouping(.never))
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 120)
        }
    }

    private var freeSpace: String {
        let values = try? TorrentEngine.downloadsURL
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        guard let bytes = values?.volumeAvailableCapacityForImportantUsage else { return "—" }
        return Fmt.bytes(bytes)
    }
}
