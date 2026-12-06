import SwiftUI

/// The two top-level functions of the app, switched via a segmented control at
/// the top of the root screen (rather than a tab bar).
enum AppSection: String, CaseIterable, Identifiable {
    case library, discover

    var id: Self { self }

    var label: String {
        switch self {
        case .library: "Library"
        case .discover: "Discover"
        }
    }
}

/// Compact corner control that flips to the *other* section. Sits in each
/// screen's header rather than a full-width segmented bar.
struct SectionSwitchButton: View {
    @Binding var selection: AppSection

    private var other: AppSection {
        selection == .library ? .discover : .library
    }

    var body: some View {
        Button {
            withAnimation { selection = other }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: 11, weight: .semibold))
                Text(other.label)
                    .font(.sans(13, .semibold))
            }
            .foregroundStyle(Theme.accent)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Theme.accentTint, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct ContentView: View {
    @Environment(AudioPlayerManager.self) private var audioManager
    @Environment(DataProvider.self) private var dataProvider
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var showingFullPlayer = false
    @State private var section: AppSection = .library

    var body: some View {
        ZStack(alignment: .bottom) {
            // Two top-level sections switched via a segmented control in each
            // screen's header. Settings is still reached via a gear button in
            // the Library header (presented as a sheet) rather than a tab.
            Group {
                switch section {
                case .library: LibraryView(section: $section)
                case .discover: DiscoverView(section: $section)
                }
            }
            .padding(.bottom, audioManager.isLoaded ? 72 : 0)
            // Theme fonts are sized when created, so rebuild the screens when the text size changes.
            .id(dynamicTypeSize)

            if audioManager.isLoaded {
                VStack(spacing: 0) {
                    Divider()
                    MiniPlayerBar(manager: audioManager, onExpand: { showingFullPlayer = true })
                }
                .transition(.move(edge: .bottom))
            }
        }
        .animation(.easeInOut(duration: 0.25), value: audioManager.isLoaded)
        .alert("Something went wrong", isPresented: Binding(
            get: { dataProvider.actionError != nil },
            set: { if !$0 { dataProvider.actionError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(dataProvider.actionError ?? "")
        }
        .sheet(isPresented: $showingFullPlayer) {
            NowPlayingView(manager: audioManager)
                .presentationDragIndicator(.visible)
        }
    }
}

#Preview {
    ContentView()
        .environment(AuthManager())
        .environment(DataProvider())
        .environment(DiscoverProvider())
        .environment(AudioPlayerManager())
}
