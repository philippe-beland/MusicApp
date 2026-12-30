import SwiftUI

/// Top-level destinations. The tab view adapts: a bottom tab bar on iPhone, a top bar that
/// can become a sidebar on iPad, and a sidebar on Mac.
enum AppTab: Hashable {
    case today, library, discover
}

struct ContentView: View {
    @Environment(AudioPlayerManager.self) private var audioManager
    @Environment(DataProvider.self) private var dataProvider
    @State private var showingFullPlayer = false
    @State private var tab: AppTab = .today

    var body: some View {
        TabView(selection: $tab) {
            Tab("Today", systemImage: "sun.max", value: AppTab.today) {
                TodayView().miniPlayerInset(audioManager, expand: $showingFullPlayer)
            }
            Tab("Library", systemImage: "books.vertical", value: AppTab.library) {
                LibraryView().miniPlayerInset(audioManager, expand: $showingFullPlayer)
            }
            Tab("Discover", systemImage: "sparkles", value: AppTab.discover) {
                DiscoverView().miniPlayerInset(audioManager, expand: $showingFullPlayer)
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .modifier(PlayerAccessory(manager: audioManager, expand: $showingFullPlayer))
        // Very large accessibility sizes break the dense rows; cap just past the standard range.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .sheet(isPresented: $showingFullPlayer) {
            NowPlayingView(manager: audioManager)
                .presentationDragIndicator(.visible)
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { dataProvider.actionError != nil },
            set: { if !$0 { dataProvider.actionError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(dataProvider.actionError ?? "")
        }
    }
}

// MARK: - Mini player placement

/// iOS 26.1+: the mini player is the tab bar's bottom accessory (it sits above the tab bar and
/// collapses inline with it). Earlier systems get `miniPlayerInset` on each tab instead.
private struct PlayerAccessory: ViewModifier {
    let manager: AudioPlayerManager
    @Binding var expand: Bool

    func body(content: Content) -> some View {
        #if os(iOS)
        if #available(iOS 26.1, *) {
            content.tabViewBottomAccessory(isEnabled: manager.isLoaded) {
                MiniPlayerBar(manager: manager, onExpand: { expand = true })
            }
        } else {
            content
        }
        #else
        content   // macOS has no bottom accessory: each tab shows `miniPlayerInset` instead.
        #endif
    }
}

private struct MiniPlayerInset: ViewModifier {
    let manager: AudioPlayerManager
    @Binding var expand: Bool

    func body(content: Content) -> some View {
        #if os(iOS)
        if #available(iOS 26.1, *) {
            content
        } else {
            inset(content)
        }
        #else
        inset(content)
        #endif
    }

    private func inset(_ content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            if manager.isLoaded {
                VStack(spacing: 0) {
                    Divider()
                    MiniPlayerBar(manager: manager, onExpand: { expand = true })
                }
                .background(.bar)
            }
        }
    }
}

extension View {
    /// Shows the mini player above the tab bar on systems without the bottom accessory.
    fileprivate func miniPlayerInset(_ manager: AudioPlayerManager, expand: Binding<Bool>) -> some View {
        modifier(MiniPlayerInset(manager: manager, expand: expand))
    }
}

#Preview {
    ContentView()
        .environment(AuthManager())
        .environment(DataProvider())
        .environment(DiscoverProvider())
        .environment(AudioPlayerManager())
}
