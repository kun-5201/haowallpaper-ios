import SwiftUI

@main
struct HaoWallpaperApp: App {
    @StateObject private var appState = AppState()
    @StateObject private var favorites = FavoritesStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(appState)
                .environmentObject(favorites)
                .task {
                    await appState.loadCategoriesIfNeeded()
                }
        }
    }
}
