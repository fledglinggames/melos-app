import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var audioEngine: AudioEngine
    @EnvironmentObject var queueManager: QueueManager
    @State private var skipIntervalSeconds: Int = AppSettings.default.skipIntervalSeconds
    @State private var confirmClearQueue: Bool = AppSettings.default.confirmClearQueue
    @State private var showClearQueueConfirmation = false

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
    }

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("Playback")) {
                    Picker("Skip Interval", selection: $skipIntervalSeconds) {
                        ForEach(AppSettings.skipIntervalOptions, id: \.self) { seconds in
                            Text("\(seconds) seconds").tag(seconds)
                        }
                    }
                    .onChange(of: skipIntervalSeconds) { newValue in
                        audioEngine.skipInterval = TimeInterval(newValue)
                        audioEngine.nowPlayingService?.updateSkipIntervals(TimeInterval(newValue))
                        saveSettings()
                    }
                }

                Section(header: Text("On Clear Queue")) {
                    Picker("Confirm modal", selection: $confirmClearQueue) {
                        Text("On").tag(true)
                        Text("Off").tag(false)
                    }
                    .onChange(of: confirmClearQueue) { _ in
                        saveSettings()
                    }
                }

                Section(header: Text("Queue")) {
                    Button(role: .destructive) {
                        if confirmClearQueue {
                            showClearQueueConfirmation = true
                        } else {
                            clearQueue()
                        }
                    } label: {
                        HStack {
                            Text("Clear Queue")
                            Spacer()
                            Text("\(queueManager.count) item\(queueManager.count == 1 ? "" : "s")")
                                .foregroundColor(.secondary)
                        }
                    }
                    .disabled(queueManager.isEmpty)
                }

                Section(header: Text("About")) {
                    HStack {
                        Text("Version")
                        Spacer()
                        Text(appVersion)
                            .foregroundColor(.secondary)
                    }
                }
            }
            .navigationTitle("Settings")
            .alert("Clear Queue?", isPresented: $showClearQueueConfirmation) {
                Button("Cancel", role: .cancel) {}
                Button("Clear Queue", role: .destructive) {
                    clearQueue()
                }
            } message: {
                Text("This will stop playback and remove all items from the queue.")
            }
        }
        .navigationViewStyle(.stack)
        .onAppear {
            if let settings = PersistenceService.load(AppSettings.self, from: PersistenceService.settingsURL) {
                skipIntervalSeconds = settings.skipIntervalSeconds
                confirmClearQueue = settings.confirmClearQueue
            }
        }
    }

    private func clearQueue() {
        audioEngine.stop()
        queueManager.clearQueue()
    }

    private func saveSettings() {
        let settings = AppSettings(skipIntervalSeconds: skipIntervalSeconds, confirmClearQueue: confirmClearQueue)
        PersistenceService.save(settings, to: PersistenceService.settingsURL)
    }
}
