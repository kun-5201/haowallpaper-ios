import SwiftUI

/// 筛选结果页的导航目标：带筛选条件的 query + 标题。
struct FilterDestination: Hashable {
    let query: WallpaperQuery
    let title: String
}

/// 筛选结果页：纯视图（不自己加 NavigationStack），顶部宽屏 / 竖屏 / 动态
/// 三段切换（改 kind 即改 wpType，重建 query 重新加载），下面嵌列表。
struct FilterResultView: View {
    let query: WallpaperQuery
    let title: String

    @State private var currentQuery: WallpaperQuery
    /// 三段切换用下标（ListKind 不声明 Hashable，Picker 选下标再映射）。
    @State private var kindIndex: Int

    private let kinds: [ListKind] = [.wide, .tall, .dynamic]

    init(query: WallpaperQuery, title: String) {
        self.query = query
        self.title = title
        _currentQuery = State(initialValue: query)
        _kindIndex = State(initialValue: [.wide, .tall, .dynamic].firstIndex(of: query.kind) ?? 0)
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("类型", selection: $kindIndex) {
                Text("宽屏").tag(0)
                Text("竖屏").tag(1)
                Text("动态").tag(2)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.top, 8)
            .onChange(of: kindIndex) { _ in
                let kind = kinds[kindIndex]
                currentQuery = WallpaperQuery(
                    kind: kind,
                    sortType: currentQuery.sortType,
                    filter: currentQuery.filter,
                    titleOverride: currentQuery.titleOverride
                )
            }

            WallpaperListView(query: currentQuery)
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
