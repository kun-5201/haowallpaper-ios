import SwiftUI

/// 底部 6 个 tab：宽屏 / 竖屏 / 动态 / 头像 / 搜索 / 我的。
///
/// 不用系统 TabView：6 个 tab 超过系统 5 个的上限会把多的收进「更多」，
/// 而且 `.toolbar(.hidden, for: .tabBar)` 在 iOS 26 上藏不住系统栏——
/// v1.0.2 真机上就是自绘栏 + 系统栏两层叠在一起（系统栏还带个 More）。
/// 改成 ZStack + 自绘液态玻璃胶囊栏，6 个 tab 自己切，系统栏彻底没有：
/// 切过的 tab 常驻内存（状态、滚动位置、已加载列表都在），
/// 没切过的 tab 不挂载、不请求接口。
///
/// 下面各页底部留的 88pt 就是给这个悬浮栏留的。
struct ContentView: View {
    @State private var selectedTab = 0
    @State private var visitedTabs: Set<Int> = [0]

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
            ZStack {
                if visitedTabs.contains(0) {
                    WallpaperListView(kind: .wide)
                        .opacity(selectedTab == 0 ? 1 : 0)
                        .disabled(selectedTab != 0)
                }
                if visitedTabs.contains(1) {
                    WallpaperListView(kind: .tall)
                        .opacity(selectedTab == 1 ? 1 : 0)
                        .disabled(selectedTab != 1)
                }
                if visitedTabs.contains(2) {
                    WallpaperListView(kind: .dynamic)
                        .opacity(selectedTab == 2 ? 1 : 0)
                        .disabled(selectedTab != 2)
                }
                if visitedTabs.contains(3) {
                    WallpaperListView(kind: .avatar)
                        .opacity(selectedTab == 3 ? 1 : 0)
                        .disabled(selectedTab != 3)
                }
                if visitedTabs.contains(4) {
                    SearchView()
                        .opacity(selectedTab == 4 ? 1 : 0)
                        .disabled(selectedTab != 4)
                }
                if visitedTabs.contains(5) {
                    ProfileView()
                        .opacity(selectedTab == 5 ? 1 : 0)
                        .disabled(selectedTab != 5)
                }
            }

            // 自绘悬浮 tab 栏：6 个一样宽，选中态高亮。
            HStack(spacing: 0) {
                ForEach(tabs.indices, id: \.self) { index in
                    Button {
                        select(index)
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

    private func select(_ index: Int) {
        visitedTabs.insert(index)
        selectedTab = index
    }
}
