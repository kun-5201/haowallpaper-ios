import SwiftUI

/// 分类 tab：分四组展示站方现行 facet 体系（17 类 / 14 色 / 9 心情 / 15 版式），
/// 再加两组旧体系：旧色系（可筛）、K 数档（仅展示，不可筛）。
/// 点任一可筛项进筛选结果页（wpType 默认 "1" 宽屏，title 用该项名字）。
struct CategoryView: View {
    @EnvironmentObject private var appState: AppState

    /// facets 加载完成标志：loadFacetsIfNeeded 跑完后仍无 facets 即视为失败，显示重试。
    @State private var facetsLoaded = false
    @State private var facetLoadAttempt = 0
    @State private var showKTierAlert = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let facets = appState.facets {
                        categorySection(facets.category)
                        colorSection(facets.color)
                        moodSection(facets.mood)
                        layoutSection(facets.layout)
                    } else if facetsLoaded {
                        // 加载完成仍无数据：失败态 + 重试。
                        VStack(spacing: 12) {
                            Text("分类加载失败")
                                .foregroundColor(.secondary)
                            Button("重试") {
                                facetsLoaded = false
                                facetLoadAttempt += 1
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 40)
                    } else {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding(.top, 40)
                    }

                    oldColorSection
                    kTierSection
                }
                .padding()
                // 再留 88pt，避开 iOS 26 悬浮 tab 栏。
                .safeAreaInset(edge: .bottom) {
                    Color.clear.frame(height: 88)
                }
            }
            .navigationTitle("分类")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: FilterDestination.self) { destination in
                FilterResultView(query: destination.query, title: destination.title)
            }
            .alert("K 数档暂不支持按档筛选", isPresented: $showKTierAlert) {
                Button("知道了", role: .cancel) {}
            }
            .task(id: facetLoadAttempt) {
                await appState.loadCategoriesIfNeeded()
                await appState.loadFacetsIfNeeded()
                facetsLoaded = true
            }
        }
    }

    // MARK: - facet 四组

    /// ① 内容分类 17 类：2 列宫格，名 + hint 小字。
    private func categorySection(_ items: [FacetItem]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("内容分类")
                .font(.headline)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(items) { item in
                    NavigationLink(value: destination(filter: filter(category: item.id), title: item.name)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name)
                                .font(.subheadline)
                            if let hint = item.hint, !hint.isEmpty {
                                Text(hint)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(Color.gray.opacity(0.12))
                        .cornerRadius(10)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    /// ② 颜色 14 色：色块圆点 + 名。
    private func colorSection(_ items: [FacetItem]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("颜色")
                .font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 76))], spacing: 10) {
                ForEach(items) { item in
                    NavigationLink(value: destination(filter: filter(color: item.id), title: item.name)) {
                        VStack(spacing: 6) {
                            Circle()
                                .fill(Self.color(for: item.swatch))
                                .frame(width: 28, height: 28)
                                .overlay(Circle().stroke(Color.gray.opacity(0.3), lineWidth: 1))
                            Text(item.name)
                                .font(.caption)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(Color.gray.opacity(0.12))
                        .cornerRadius(10)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    /// ③ 心情 9 种：chips。
    private func moodSection(_ items: [FacetItem]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("心情")
                .font(.headline)
            chipFlow(items) { item in
                destination(filter: filter(mood: item.id), title: item.name)
            }
        }
    }

    /// ④ 版式 15 种：按 group 字段分三组出小标题，每组 chips。
    private func layoutSection(_ items: [FacetItem]) -> some View {
        let grouped = Dictionary(grouping: items, by: { $0.group ?? "其他" })
        // 组标题按原站顺序排：放图标的地方 / 主体位置与大小 / 画面形式，其余放最后。
        let preferredOrder = ["放图标的地方", "主体位置与大小", "画面形式"]
        let groupNames = grouped.keys.sorted { a, b in
            let ai = preferredOrder.firstIndex(of: a) ?? Int.max
            let bi = preferredOrder.firstIndex(of: b) ?? Int.max
            return ai == bi ? a < b : ai < bi
        }
        return VStack(alignment: .leading, spacing: 10) {
            Text("版式")
                .font(.headline)
            ForEach(groupNames, id: \.self) { groupName in
                VStack(alignment: .leading, spacing: 8) {
                    Text(groupName)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    chipFlow(grouped[groupName] ?? []) { item in
                        destination(filter: filter(layout: item.id), title: item.name)
                    }
                }
            }
        }
    }

    /// 一排排不下的 chips 自动换行（用 LazyVGrid 自适应列实现）。
    private func chipFlow(_ items: [FacetItem], destination: @escaping (FacetItem) -> FilterDestination) -> some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 76))],
            alignment: .leading, spacing: 8
        ) {
            ForEach(items) { item in
                NavigationLink(value: destination(item)) {
                    Text(item.name)
                        .font(.subheadline)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(Color.gray.opacity(0.15))
                        .cornerRadius(16)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - 旧体系两组

    /// 旧色系 chips：点按进结果页，filter.colorId 用该项 id。
    private var oldColorSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("旧色系")
                .font(.headline)
            if appState.oldColors.isEmpty {
                Text("暂无")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 76))],
                    alignment: .leading, spacing: 8
                ) {
                    ForEach(appState.oldColors) { item in
                        NavigationLink(value: destination(filter: filter(colorId: item.id), title: item.typeName)) {
                            Text(item.typeName)
                                .font(.subheadline)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(Color.gray.opacity(0.15))
                                .cornerRadius(16)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    /// K 数档：只做静态列表展示，不编筛选行为；点按弹提示。
    private var kTierSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("K 数档")
                .font(.headline)
            if appState.kTiers.isEmpty {
                Text("暂无")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } else {
                VStack(spacing: 0) {
                    ForEach(appState.kTiers) { tier in
                        Button {
                            showKTierAlert = true
                        } label: {
                            HStack {
                                Text(tier.typeName)
                                    .font(.subheadline)
                                Spacer()
                                Text("仅展示")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            .padding(.vertical, 10)
                        }
                        .buttonStyle(.plain)
                        Divider()
                    }
                }
            }
        }
    }

    // MARK: - 构造

    private func destination(filter: WallpaperFilter, title: String) -> FilterDestination {
        FilterDestination(
            query: WallpaperQuery(
                kind: .wide,
                sortType: ListKind.wide.defaultSortType,
                filter: filter,
                titleOverride: nil
            ),
            title: title
        )
    }

    private func filter(
        typeId: String? = nil, colorId: String? = nil,
        category: String? = nil, color: String? = nil,
        mood: String? = nil, layout: String? = nil,
        lbName: String? = nil, isFavorites: Bool = false
    ) -> WallpaperFilter {
        WallpaperFilter(
            typeId: typeId, colorId: colorId, category: category, color: color,
            mood: mood, layout: layout, lbName: lbName, isFavorites: isFavorites
        )
    }

    /// swatch 是 hex 或 linear-gradient 字符串：hex 直接解析成 Color，
    /// gradient 字符串一律用灰色圆点代替，解析失败也用灰色。
    static func color(for swatch: String?) -> Color {
        guard let swatch else { return .gray }
        let text = swatch.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.lowercased().contains("gradient") else { return .gray }
        var hex = text
        if hex.hasPrefix("#") { hex.removeFirst() }
        // 支持 #RGB 简写与 #RRGGBB。
        if hex.count == 3, let value = UInt64(hex, radix: 16) {
            let r = Double((value >> 8) & 0xF) / 15.0
            let g = Double((value >> 4) & 0xF) / 15.0
            let b = Double(value & 0xF) / 15.0
            return Color(red: r, green: g, blue: b)
        }
        guard hex.count == 6, let value = UInt64(hex, radix: 16) else { return .gray }
        return Color(
            red: Double((value >> 16) & 0xFF) / 255.0,
            green: Double((value >> 8) & 0xFF) / 255.0,
            blue: Double(value & 0xFF) / 255.0
        )
    }
}
