import SwiftUI

/// 列表页链接目标：点卡片进详情页，或进头像裁剪（头像 tab 用）。
enum WallpaperListLinkDestination {
    case detail
    case avatarCrop
}

/// 纯列表组件：没有自己的 NavigationStack，靠祖先的 NavigationStack 解析
/// .navigationDestination(for: WallpaperItem.self)。
/// 排序 9 档 chips（WallpaperSort.all）、已选筛选项 chips、上拉翻页、
/// 下拉刷新、底部翻页栏 + 跳页；网络失败 / 解密失败显示中文错误 + 重试按钮。
/// 排序和筛选项用本地 @State（由 query 的初始值初始化），父级 query 变化时
/// （发现页切宽屏/竖屏/动态、筛选结果页切类型）同步重置并重新加载。
struct WallpaperListView: View {
    let query: WallpaperQuery
    let linkDestination: WallpaperListLinkDestination

    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var authStore: AuthStore

    @State private var items: [WallpaperItem] = []
    @State private var page = 1
    @State private var totalPages = 1
    /// 站方 capped 标记：total 被封顶到 2000 页，翻到头时提示换筛选条件。
    @State private var capped = false
    @State private var sortType: Int
    @State private var activeFilter: WallpaperFilter
    /// 服务端收藏态：wtId -> 是否已收藏（仅登录时查，失败静默跳过）。
    @State private var serverFavorited: [String: Bool] = [:]
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var errorMessage: String? = nil
    @State private var loadMoreError: String? = nil
    @State private var formatChanged = false
    @State private var showPageJump = false
    @State private var jumpText = ""
    /// 当前加载任务：点分类/排序/翻页时取消上一次没跑完的加载、立刻开始新的，
    /// 点了就有反应，不会因为上一次加载还没回来就把这次点按悄悄丢掉。
    @State private var loadTask: Task<Void, Never>? = nil
    /// 加载序号：只有最新一次加载能改列表、清 loading 标志，旧的回来也作废。
    @State private var loadID = 0
    /// 首次加载标志：从详情页返回时 .task 会再跑一次，这里只让第一次
    /// 真正加载，返回时不再重置到第 1 页，列表和滚动位置都留在原地。
    @State private var hasLoaded = false
    /// 最后点进详情的那张壁纸：返回时滚回它所在的位置。
    @State private var lastViewedId: String? = nil
    @State private var restoreNeeded = false

    init(query: WallpaperQuery, linkDestination: WallpaperListLinkDestination = .detail) {
        self.query = query
        self.linkDestination = linkDestination
        _sortType = State(initialValue: query.sortType)
        _activeFilter = State(initialValue: query.filter)
    }

    /// 兼容旧调用：按 kind 默认排序、空筛选。
    init(kind: ListKind) {
        self.init(query: WallpaperQuery(
            kind: kind,
            sortType: kind.defaultSortType,
            filter: WallpaperFilter(
                typeId: nil, colorId: nil, category: nil, color: nil,
                mood: nil, layout: nil, lbName: nil, isFavorites: false
            ),
            titleOverride: nil
        ))
    }

    private var hasMore: Bool { page < totalPages }

    var body: some View {
        VStack(spacing: 0) {
            // 排序 9 档横向滚动 chips（1 最新 2 推荐 3 昨日热门 4 近三天热门
            // 5 上周热门 6 上月热门 7 近3月热门 8 近半年热门 9 去年热榜）。
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(WallpaperSort.all, id: \.value) { entry in
                        sortChip(label: entry.label, selected: sortType == entry.value) {
                            guard sortType != entry.value else { return }
                            sortType = entry.value
                            requestLoad(reset: true)
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
            }

            // 已选筛选项：有点叉清该项 +「清除全部」；清除后重置加载。
            if !activeFilterChips.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(activeFilterChips, id: \.key) { chip in
                            filterChip(label: chip.label) {
                                clearFilter(chip.key)
                            }
                        }
                        Button("清除全部") {
                            activeFilter = WallpaperFilter(
                                typeId: nil, colorId: nil, category: nil, color: nil,
                                mood: nil, layout: nil, lbName: nil, isFavorites: false
                            )
                            requestLoad(reset: true)
                        }
                        .font(.subheadline)
                        .foregroundColor(.red)
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 8)
                }
            }

            // 列表 / 错误 / 空态
            if formatChanged {
                formatChangedView
            } else if let errorMessage, items.isEmpty {
                errorView(message: errorMessage)
            } else if items.isEmpty && !isLoading {
                emptyView
            } else {
                listView
            }
        }
        .task {
            await appState.loadCategoriesIfNeeded()
            await appState.loadFacetsIfNeeded()
            // 只在第一次出现时加载；从详情页返回时 .task 会再跑，
            // 这里直接跳过，不重置、不回第 1 页。
            if !hasLoaded {
                hasLoaded = true
                await runLoad(reset: true)
            }
        }
        .onChange(of: query) { _ in
            // 父级 query 变了（发现页切类型、筛选结果页切类型/进新筛选）：
            // 排序和筛选项跟 query 同步，重置加载；旧的返回位置作废。
            sortType = query.sortType
            activeFilter = query.filter
            lastViewedId = nil
            restoreNeeded = false
            requestLoad(reset: true)
        }
    }

    // MARK: - 已选筛选项

    private enum ActiveFilterKey: Hashable {
        case typeId, colorId, category, color, mood, layout, lbName, isFavorites
    }

    /// 当前生效的筛选项（label 用 facet/旧分类名，查不到就用 id 原值）。
    private var activeFilterChips: [(key: ActiveFilterKey, label: String)] {
        var chips: [(key: ActiveFilterKey, label: String)] = []
        let f = activeFilter
        if let typeId = f.typeId, !typeId.isEmpty {
            chips.append((.typeId, appState.categoryName(for: typeId) ?? typeId))
        }
        if let colorId = f.colorId, !colorId.isEmpty {
            chips.append((.colorId, appState.oldColors.first { $0.id == colorId }?.typeName ?? colorId))
        }
        if let category = f.category, !category.isEmpty {
            chips.append((.category, facetName(category, in: appState.facets?.category) ?? category))
        }
        if let color = f.color, !color.isEmpty {
            chips.append((.color, facetName(color, in: appState.facets?.color) ?? color))
        }
        if let mood = f.mood, !mood.isEmpty {
            chips.append((.mood, facetName(mood, in: appState.facets?.mood) ?? mood))
        }
        if let layout = f.layout, !layout.isEmpty {
            chips.append((.layout, facetName(layout, in: appState.facets?.layout) ?? layout))
        }
        if let lbName = f.lbName, !lbName.isEmpty {
            chips.append((.lbName, "「\(lbName)」"))
        }
        if f.isFavorites == true {
            chips.append((.isFavorites, "已收藏"))
        }
        return chips
    }

    private func facetName(_ id: String, in items: [FacetItem]?) -> String? {
        items?.first { $0.id == id }?.name
    }

    /// 清掉某一项筛选（其余项保留），重置加载。
    private func clearFilter(_ key: ActiveFilterKey) {
        let f = activeFilter
        activeFilter = WallpaperFilter(
            typeId: key == .typeId ? nil : f.typeId,
            colorId: key == .colorId ? nil : f.colorId,
            category: key == .category ? nil : f.category,
            color: key == .color ? nil : f.color,
            mood: key == .mood ? nil : f.mood,
            layout: key == .layout ? nil : f.layout,
            lbName: key == .lbName ? nil : f.lbName,
            isFavorites: key == .isFavorites ? false : f.isFavorites
        )
        requestLoad(reset: true)
    }

    // MARK: - 子视图

    private var listView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(columns: query.kind.columns, spacing: 12) {
                    ForEach(items) { item in
                        Group {
                            if linkDestination == .avatarCrop {
                                NavigationLink(value: AvatarCropTarget(item: item)) {
                                    WallpaperCardView(
                                        item: item, kind: query.kind,
                                        serverFavorited: serverFavorited[item.wtId] ?? false
                                    )
                                }
                            } else {
                                NavigationLink(value: item) {
                                    WallpaperCardView(
                                        item: item, kind: query.kind,
                                        serverFavorited: serverFavorited[item.wtId] ?? false
                                    )
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .id(item.wtId)
                        .simultaneousGesture(TapGesture().onEnded {
                            // 记住点进去的那张，返回时滚回它。
                            lastViewedId = item.wtId
                            restoreNeeded = true
                        })
                        .onAppear {
                            if item == items.last {
                                requestLoad(reset: false)
                            }
                        }
                    }
                    if isLoadingMore {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .gridCellColumns(query.kind.columns.count)
                    }
                }
                .padding()
                if let loadMoreError {
                    Button("加载失败（\(loadMoreError)），点按重试") {
                        requestLoad(reset: false)
                    }
                    .font(.caption)
                    .foregroundColor(.red)
                    .padding(.bottom)
                }
            }
            .onAppear {
                // 从详情页返回：滚回点进去的那张壁纸所在的位置，
                // 而不是回到第 1 页；那张不在当前列表里就不滚。
                if restoreNeeded, let id = lastViewedId,
                   items.contains(where: { $0.wtId == id }) {
                    restoreNeeded = false
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 120_000_000)
                        withAnimation(.none) {
                            proxy.scrollTo(id, anchor: .center)
                        }
                    }
                }
            }
            // 底部留白 132pt：给透明翻页悬浮条 + 悬浮 tab 栏留位置，
            // 最后一行壁纸不被它们盖住。
            .safeAreaInset(edge: .bottom) {
                Color.clear.frame(height: 132)
            }
            .refreshable {
                await runLoad(reset: true)
            }
            // 翻页栏：透明毛玻璃悬浮条，紧贴在底部 tab 栏上面
            // （底边离屏底 78pt），透过它能看到下面的壁纸，
            // 不再是一整条实色栏盖住壁纸。
            .overlay(alignment: .bottom) {
                VStack(spacing: 6) {
                    // 2000 页封顶提示（站方 capped 字段）：翻到头时显示原站文案，
                    // 提示换个筛选条件找更深处的壁纸。
                    if capped, page >= totalPages, totalPages > 0 {
                        Text("已到可翻页上限（共 \(totalPages) 页）。换个分类、色系或排序，能找到更深处的壁纸。")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(.ultraThinMaterial, in: Capsule())
                    }
                    pageBar
                }
                .padding(.bottom, 78)
            }
        }
        .navigationDestination(for: WallpaperItem.self) { item in
            DetailView(item: item)
        }
        .sheet(isPresented: $showPageJump) {
            pageJumpSheet
        }
    }

    /// 底部翻页栏：上一页 / 第 X 页 / 共 Y 页 / 下一页。
    /// 透明毛玻璃胶囊悬浮条（不是满宽实色栏），紧贴 tab 栏上面。
    private var pageBar: some View {
        HStack(spacing: 12) {
            Button {
                requestLoadPage(page - 1, reset: true)
            } label: {
                Label("上一页", systemImage: "chevron.left")
            }
            .disabled(page <= 1 || isLoading || isLoadingMore)

            Button("第 \(page) 页 / 共 \(totalPages) 页") {
                jumpText = String(page)
                showPageJump = true
            }
            .font(.subheadline)

            Button {
                requestLoadPage(page + 1, reset: true)
            } label: {
                Label("下一页", systemImage: "chevron.right")
            }
            .disabled(!hasMore || isLoading || isLoadingMore)
        }
        .font(.subheadline)
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
    }

    /// 跳页弹窗：输入页码跳转，常用页码点一下就跳。
    private var pageJumpSheet: some View {
        NavigationView {
            VStack(alignment: .leading, spacing: 16) {
                Text("共 \(totalPages) 页，输入页码跳转")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                HStack {
                    TextField("页码", text: $jumpText)
                        .keyboardType(.numberPad)
                        .textFieldStyle(.roundedBorder)
                    Button("跳转") {
                        jumpToPage()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(Int(jumpText) == nil)
                }
                Text("常用页码")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                let quickPages = [1, 5, 10, 50, 100, 500, 1000, 2000].filter { $0 <= totalPages }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 64))], spacing: 10) {
                    ForEach(quickPages, id: \.self) { number in
                        Button("第 \(number) 页") {
                            jumpText = String(number)
                            jumpToPage()
                        }
                        .buttonStyle(.bordered)
                    }
                }
                Spacer()
            }
            .padding()
            .navigationTitle("跳到指定页")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("取消") { showPageJump = false }
                }
            }
        }
    }

    private func jumpToPage() {
        guard let number = Int(jumpText),
              number >= 1, number <= totalPages
        else { return }
        showPageJump = false
        requestLoadPage(number, reset: true)
    }

    private var emptyView: some View {
        VStack(spacing: 12) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.largeTitle)
                .foregroundColor(.secondary)
            Text("暂无壁纸")
                .foregroundColor(.secondary)
            Button("重新加载") {
                requestLoad(reset: true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func errorView(message: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "wifi.exclamationmark")
                .font(.largeTitle)
                .foregroundColor(.secondary)
            Text(message)
                .multilineTextAlignment(.center)
                .foregroundColor(.secondary)
                .padding(.horizontal)
            Button("重试") {
                requestLoad(reset: true)
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var formatChangedView: some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle")
                .font(.largeTitle)
                .foregroundColor(.orange)
            Text("接口格式变了，请等新版")
                .multilineTextAlignment(.center)
                .foregroundColor(.secondary)
                .padding(.horizontal)
            Button("重试") {
                requestLoad(reset: true)
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func sortChip(label: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(label, action: action)
            .font(.subheadline)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(selected ? Color.accentColor : Color.gray.opacity(0.15))
            .foregroundColor(selected ? .white : .primary)
            .cornerRadius(16)
    }

    private func filterChip(label: String, onClear: @escaping () -> Void) -> some View {
        HStack(spacing: 4) {
            Text(label)
            Button {
                onClear()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2)
            }
        }
        .font(.subheadline)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Color.accentColor.opacity(0.15))
        .foregroundColor(.primary)
        .cornerRadius(16)
    }

    // MARK: - 加载

    /// 点按入口（分类/排序/翻页/重试都走这里）：取消上一次没跑完的加载，
    /// 立刻开始新的——点了就有反应，不会悄悄丢掉点按。
    private func requestLoad(reset: Bool) {
        requestLoadPage(reset ? 1 : page + 1, reset: reset)
    }

    /// 点按入口（跳页/上一页/下一页）：同上，指定目标页。
    private func requestLoadPage(_ targetPage: Int, reset: Bool) {
        // 换页/换排序/下拉刷新都是主动重置，旧的返回位置作废。
        if reset {
            lastViewedId = nil
            restoreNeeded = false
        }
        loadTask?.cancel()
        loadID += 1
        let id = loadID
        loadTask = Task { await loadPage(targetPage, reset: reset, id: id) }
    }

    /// 下拉刷新 / 首次加载用：跟上面同一套取消逻辑，但要等它跑完
    ///（刷新转圈、首次加载都靠这个 await 结束）。
    private func runLoad(reset: Bool) async {
        loadTask?.cancel()
        loadID += 1
        let id = loadID
        let task = Task { await loadPage(reset ? 1 : page + 1, reset: reset, id: id) }
        loadTask = task
        await task.value
    }

    private func loadPage(_ targetPage: Int, reset: Bool, id: Int) async {
        if reset {
            isLoading = true
        } else {
            guard hasMore else { return }
            isLoadingMore = true
        }
        defer {
            // 只有最新一次加载能清标志；被取消的旧加载回来也不许清。
            if id == loadID {
                isLoading = false
                isLoadingMore = false
            }
        }
        errorMessage = nil
        loadMoreError = nil
        formatChanged = false
        // 400/429 这类站方限流在 fetchEncrypted 里已经退避重试过，
        // 这里只调一次，失败就如实报错、不连着重试，避免越限越狠。
        do {
            let result = try await HaoAPI.fetchWallpapers(
                page: targetPage,
                sortType: sortType,
                wpType: query.kind.wpType,
                typeId: activeFilter.typeId,
                lbName: activeFilter.lbName,
                colorId: activeFilter.colorId,
                category: activeFilter.category,
                color: activeFilter.color,
                mood: activeFilter.mood,
                layout: activeFilter.layout,
                isFavorites: activeFilter.isFavorites
            )
            guard id == loadID, !Task.isCancelled else { return }
            if reset {
                items = result.list
            } else {
                items.append(contentsOf: result.list)
            }
            page = targetPage
            totalPages = result.pages ?? targetPage
            capped = result.capped ?? false
            await refreshServerFavorited(for: result.list, id: id)
        } catch is CancellationError {
            return
        } catch let error as APIError {
            guard id == loadID, !Task.isCancelled else { return }
            if case .formatChanged = error {
                formatChanged = true
                return
            }
            if reset {
                errorMessage = error.errorDescription
            } else {
                // 翻页失败不丢已有内容，只在底部给一个带真实原因的重试按钮。
                loadMoreError = error.errorDescription
            }
        } catch {
            guard id == loadID, !Task.isCancelled else { return }
            if reset {
                errorMessage = error.localizedDescription
            } else {
                loadMoreError = error.localizedDescription
            }
        }
    }

    /// 登录时每页加载成功后查一次本页的服务端收藏态；失败静默跳过。
    private func refreshServerFavorited(for pageItems: [WallpaperItem], id: Int) async {
        guard authStore.isLoggedIn else { return }
        let ids = pageItems.map(\.wtId)
        guard !ids.isEmpty else { return }
        guard let states = try? await HaoAPI.fetchViewerWallpaperStates(ids: ids),
              id == loadID, !Task.isCancelled
        else { return }
        for (wtId, favorited) in states {
            serverFavorited[wtId] = favorited
        }
    }
}
