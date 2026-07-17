import SwiftUI

struct TabRootView: View {
    @State private var selectedTab = 0
    @EnvironmentObject var audioEngine: AudioEngine

    var body: some View {
        TabView(selection: $selectedTab) {
            LibraryView(selectedTab: $selectedTab)
                .tabItem {
                    Label("Library", systemImage: "music.note.list")
                }
                .tag(0)

            NowPlayingView()
                .tabItem {
                    Label("Now Playing", systemImage: "play.circle.fill")
                }
                .tag(1)

            SettingsView()
                .tabItem {
                    Label("Settings", systemImage: "gearshape")
                }
                .tag(2)
        }
        .accentColor(.melosPrimary)
        .alert(
            audioEngine.playbackAlert?.title ?? "Can't Play",
            isPresented: Binding(
                get: { audioEngine.playbackAlert != nil },
                set: { if !$0 { audioEngine.playbackAlert = nil } }
            ),
            presenting: audioEngine.playbackAlert
        ) { _ in
            Button("Not Now", role: .cancel) {}
            Button("Relink") {
                selectedTab = 0
                audioEngine.relinkRequested = true
            }
        } message: { alert in
            Text(alert.message)
        }
    }
}
