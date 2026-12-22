import SwiftUI

@main
struct LoliwAIApp: App {
    @StateObject private var state = AppState.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(state)
                .task { await state.bootstrap() }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        Group {
            if state.booting {
                ProgressView("加载中…")
                    .controlSize(.large)
            } else if state.loggedIn {
                MainTabView()
            } else {
                AuthView()
            }
        }
        .animation(.easeInOut(duration: 0.2), value: state.loggedIn)
    }
}

struct MainTabView: View {
    var body: some View {
        TabView {
            ConversationListView()
                .tabItem { Label("对话", systemImage: "bubble.left.and.bubble.right") }

            TavernView()
                .tabItem { Label("酒馆", systemImage: "theatermasks") }

            ImageStudioView()
                .tabItem { Label("生图", systemImage: "photo.stack") }

            GalleryView()
                .tabItem { Label("画廊", systemImage: "square.grid.2x2") }

            ProfileView()
                .tabItem { Label("我的", systemImage: "person.crop.circle") }
        }
        .tint(Color.brandPrimary)
    }
}
