import SwiftUI

/// 底部 6 个 tab：宽屏 / 竖屏 / 动态 / 头像 / 搜索 / 我的。
///
/// 系统 TabView 超过 5 个 tab 会把多的收进「更多」，所以系统 tab 栏藏掉，
/// 改用自己的液态玻璃胶囊栏（6 个一样宽，点哪个切哪个，
///
/// 下面各页底部留的 88pt 就是给这个悬浮栏留的）。
struct ContentView: View {
    @State private var selectedTab = 0

    private let tabs: [(title: String, icon: String)] = [
        ("宽屏", "rectangle.ratio.16.to.9"),
        ("竖屏", "iphone"),
        ("动态", "play.rectangle"),
        ("头像", "person.crop.circle"),
        ("搜索", "magnifyingglass"),
        ("我的", "person"),
    ]

    var body: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $selectedTab) {
                WallpaperListView(kind: .wide)
                    .tag(0)
                    .tabItem { Label("宽屏", systemImage: "rectangle.ratio.16.to.9") }
                WallpaperListView(kind: .tall)
                    .tag(1)
                    .tabItem { Label("竖屏", systemImage: "iphone") }
                WallpaperListView(kind: .dynamic)
                    .tag(2)
                    .tabItem { Label("动态", systemImage: "play.rectangle") }
                WallpaperListView(kind: .avatar)
                    .tag(3)
                    .tabItem { Label("头像", systemImage: "person.crop.circle") }
                SearchView()
                    .tag(4)
                    .tabItem { Label("搜索", systemImage: "magnifyingglass") }
                ProfileView()
                    .tag(5)
                    .tabItem { Label("我的", systemImage: "person") }
            }
            .toolbar(.hidden, for: .tabBar)

            // 自绘悬浮 tab 栏：6 个一样宽，选中态高亮。
            HStack(spacing: 0) {
                ForEach(tabs.indices, id: \.self) { index in
                    Button {
                        selectedTab = index
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: tabs[index].icon)
                                .font(.system(size: 19))
                            Text(tabs[index].title)
                                .font(.caption2)
                        }
                        .foregroundColor(selectedTab == index ? .accentColor : .secondary)
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .padding(.vertical, 9)
            .background(.ultraThinMaterial, in: Capsule())
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
    }
}
