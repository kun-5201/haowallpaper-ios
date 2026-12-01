import SwiftUI

/// 发现 tab：顶部搜索框（点按弹出搜索 sheet）、宽屏 / 竖屏 / 动态三段切换、
/// 快捷筛选（facets 分类前 6 + 颜色前 6，点按进筛选结果页），下面是壁纸列表。
/// 排序 9 档 chips 由 WallpaperListView 自带，这里不重复放。
struct DiscoverView: View {
    @EnvironmentObject private var appState: AppState

    @State private var discoverQuery = WallpaperQuery(
        kind: .wide,
        sortType: ListKind.wide.defaultSortType,
        filter: WallpaperFilter(
            typeId: nil, colorId: nil, category: nil, color: nil,
            mood: nil, layout: nil, lbName: nil, isFavorites: false
        ),
        titleOverride: nil
    )
    /// 三段切换用下标（ListKind 不声明 Hashable，Picker 选下标再映射）。
    @State private var kindIndex = 0
    @State private var showSearch = false

    private let kinds: [ListKind] = [.wide, .tall, .dynamic]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // 顶部搜索框：只是一行入口，点按弹出 SearchView 的 sheet。
                Button {
                    showSearch = true
                } label: {
                    HStack {
                        Image(systemName: "magnifyingglass")
                            .foregroundColor(.secondary)
                        Text("搜壁纸标签，如：猫、风景")
                            .foregroundColor(.secondary)
                        Spacer()
                    }
                    .padding(10)
                    .background(Color.gray.opacity(0.12))
                    .cornerRadius(10)
                }
                .buttonStyle(.plain)
                .padding(.horizontal)
                .padding(.top, 8)

                // 宽屏 / 竖屏 / 动态三段切换：改 kind（即 wpType "1" / "2" / "3,4,5,6"）。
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
                    discoverQuery = WallpaperQuery(
                        kind: kind,
                        sortType: discoverQuery.sortType,
                        filter: discoverQuery.filter,
                        titleOverride: discoverQuery.titleOverride
                    )
                }

                // 快捷筛选：分类前 6 个 + 颜色前 6 个色点，横向排列。
                if let facets = appState.facets,
                   !facets.category.isEmpty || !facets.color.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Array(facets.category.prefix(6))) { item in
                                NavigationLink(value: shortcutDestination(category: item.id, title: item.name)) {
                                    Text(item.name)
                                        .font(.subheadline)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 7)
                                        .background(Color.gray.opacity(0.15))
                                        .cornerRadius(16)
                                }
                                .buttonStyle(.plain)
                            }
                            ForEach(Array(facets.color.prefix(6))) { item in
                                NavigationLink(value: shortcutDestination(color: item.id, title: item.name)) {
                                    HStack(spacing: 6) {
                                        Circle()
                                            .fill(CategoryView.color(for: item.swatch))
                                            .frame(width: 12, height: 12)
                                        Text(item.name)
                                    }
                                    .font(.subheadline)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 7)
                                    .background(Color.gray.opacity(0.15))
                                    .cornerRadius(16)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal)
                        .padding(.vertical, 8)
                    }
                }

                WallpaperListView(query: discoverQuery)
            }
            .navigationTitle("发现")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: FilterDestination.self) { destination in
                FilterResultView(query: destination.query, title: destination.title)
            }
            .sheet(isPresented: $showSearch) {
                SearchView()
            }
            .task {
                await appState.loadFacetsIfNeeded()
            }
        }
    }

    private func shortcutDestination(category: String? = nil, color: String? = nil, title: String) -> FilterDestination {
        FilterDestination(
            query: WallpaperQuery(
                kind: discoverQuery.kind,
                sortType: discoverQuery.kind.defaultSortType,
                filter: WallpaperFilter(
                    typeId: nil, colorId: nil, category: category, color: color,
                    mood: nil, layout: nil, lbName: nil, isFavorites: false
                ),
                titleOverride: nil
            ),
            title: title
        )
    }
}
