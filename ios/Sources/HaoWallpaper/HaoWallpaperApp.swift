import SwiftUI

@main
struct HaoWallpaperApp: App {
    @StateObject private var appState = AppState()
    @StateObject private var favorites = FavoritesStore()
    @StateObject private var authStore = AuthStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(appState)
                .environmentObject(favorites)
                .environmentObject(authStore)
                .task {
                    await appState.loadCategoriesIfNeeded()
                    await appState.loadFacetsIfNeeded()
                }
        }
    }
}
