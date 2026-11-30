import SwiftUI

struct ContentView: View {
    var body: some View {
        TabView {
            WallpaperListView(kind: .wide)
                .tabItem { Label("宽屏", systemImage: "rectangle.ratio.16.to.9") }
            WallpaperListView(kind: .tall)
                .tabItem { Label("竖屏", systemImage: "iphone") }
            WallpaperListView(kind: .dynamic)
                .tabItem { Label("动态", systemImage: "play.rectangle") }
            SearchView()
                .tabItem { Label("搜索", systemImage: "magnifyingglass") }
            ProfileView()
                .tabItem { Label("我的", systemImage: "person") }
        }
    }
}
