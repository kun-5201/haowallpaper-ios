import SwiftUI

/// 宽屏 / 竖屏 / 动态三个列表页共用：
/// 排序分段（最新 / 推荐 / 最热，默认最热）、分类 chips 横向滚动、
/// 上拉翻页、下拉刷新；网络失败 / 解密失败显示中文错误 + 重试按钮。
struct WallpaperListView: View {
    let kind: ListKind

    @EnvironmentObject private var appState: AppState

    @State private var items: [WallpaperItem] = []
    @State private var page = 1
    @State private var totalPages = 1
    @State private var sortType: Int

    init(kind: ListKind) {
        self.kind = kind
        _sortType = State(initialValue: kind.defaultSortType)
    }
    @State private var selectedTypeId: String? = nil
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var errorMessage: String? = nil
    @State private var loadMoreError: String? = nil
    @State private var formatChanged = false
    @State private var showSite = false
    @State private var showPageJump = false
    @State private var jumpText = ""
    /// 当前加载任务：点分类/排序/翻页时取消上一次没跑完的加载、立刻开始新的，
    /// 点了就有反应，不会因为上一次加载还没回来就把这次点按悄悄丢掉。
    @State private var loadTask: Task<Void, Never>? = nil
    /// 加载序号：只有最新一次加载能改列表、清 loading 标志，旧的回来也作废。
    @State private var loadID = 0

    private var hasMore: Bool { page < totalPages }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // 排序分段（默认最热；头像页默认是原站 headImgView 的 sortType 4）。
                Picker("排序", selection: $sortType) {
                    Text("最热").tag(3)
                    Text("最新").tag(1)
                    Text("推荐").tag(2)
                    if kind == .avatar {
                        Text("头像").tag(4)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.top, 8)
                .onChange(of: sortType) { _ in
                    requestLoad(reset: true)
                }

                // 分类 chips 横向滚动
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        categoryChip(title: "全部", typeId: nil)
                        ForEach(appState.categories) { category in
                            categoryChip(title: category.typeName, typeId: category.id)
                        }
                        if appState.categories.isEmpty, let categoriesError = appState.categoriesError {
                            Button("分类加载失败，点按重试") {
                                Task { await appState.retryCategories() }
                            }
                            .font(.caption)
                            .foregroundColor(.red)
                            .accessibilityLabel("分类加载失败：\(categoriesError)，点按重试")
                        }
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 8)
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
            .navigationTitle(kind.title)
            .navigationBarTitleDisplayMode(.inline)
            .task {
                await appState.loadCategoriesIfNeeded()
                await runLoad(reset: true)
            }
            .sheet(isPresented: $showSite) {
                WebViewSheet(url: URL(string: "https://haowallpaper.com")!, title: "哲风壁纸官网")
            }
        }
    }

    // MARK: - 子视图

    private var listView: some View {
        ScrollView {
            LazyVGrid(columns: kind.columns, spacing: 12) {
                ForEach(items) { item in
                    NavigationLink(value: item) {
                        WallpaperCardView(item: item, kind: kind)
                    }
                    .buttonStyle(.plain)
                    .onAppear {
                        if item == items.last {
                            requestLoad(reset: false)
                        }
                    }
                }
                if isLoadingMore {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .gridCellColumns(kind.columns.count)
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
        // 底部翻页栏（跟原站一样自己选页）：上一页 / 当前页 / 下一页，
        // 点页码可以输入任意页跳转；再留 88pt，避开 iOS 26 悬浮 tab 栏。
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                pageBar
                Color.clear.frame(height: 88)
            }
        }
        .refreshable {
            await runLoad(reset: true)
        }
        .navigationDestination(for: WallpaperItem.self) { item in
            DetailView(item: item)
        }
        .sheet(isPresented: $showPageJump) {
            pageJumpSheet
        }
    }

    /// 底部翻页栏：上一页 / 第 X 页 / 共 Y 页 / 下一页。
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
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(.bar)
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
            Text("接口格式变了，请用原站浏览")
                .multilineTextAlignment(.center)
                .foregroundColor(.secondary)
                .padding(.horizontal)
            Button("打开哲风壁纸官网") {
                showSite = true
            }
            .buttonStyle(.borderedProminent)
            Button("重试") {
                requestLoad(reset: true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func categoryChip(title: String, typeId: String?) -> some View {
        let selected = selectedTypeId == typeId
        return Button(title) {
            guard selectedTypeId != typeId else { return }
            selectedTypeId = typeId
            requestLoad(reset: true)
        }
        .font(.subheadline)
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(selected ? Color.accentColor : Color.gray.opacity(0.15))
        .foregroundColor(selected ? .white : .primary)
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
                wpType: kind.wpType,
                typeId: selectedTypeId
            )
            guard id == loadID, !Task.isCancelled else { return }
            if reset {
                items = result.list
            } else {
                items.append(contentsOf: result.list)
            }
            page = targetPage
            totalPages = result.pages ?? targetPage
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
}
