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
    @State private var sortType = 3
    @State private var selectedTypeId: String? = nil
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var errorMessage: String? = nil
    @State private var loadMoreFailed = false
    @State private var formatChanged = false
    @State private var showSite = false

    private var hasMore: Bool { page < totalPages }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // 排序分段
                Picker("排序", selection: $sortType) {
                    Text("最热").tag(3)
                    Text("最新").tag(1)
                    Text("推荐").tag(2)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.top, 8)
                .onChange(of: sortType) { _ in
                    Task { await load(reset: true) }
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
                await load(reset: true)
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
                            Task { await load(reset: false) }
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
            if loadMoreFailed {
                Button("加载失败，点按重试") {
                    Task { await load(reset: false) }
                }
                .font(.caption)
                .foregroundColor(.red)
                .padding(.bottom)
            }
        }
        // iOS 26 的 tab 栏是悬浮胶囊，会盖住最后一行内容；
        // 底部留出 88pt，最后一行才能完全滑到它上面。
        .safeAreaInset(edge: .bottom) {
            Color.clear.frame(height: 88)
        }
        .refreshable {
            await load(reset: true)
        }
        .navigationDestination(for: WallpaperItem.self) { item in
            DetailView(item: item)
        }
    }

    private var emptyView: some View {
        VStack(spacing: 12) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.largeTitle)
                .foregroundColor(.secondary)
            Text("暂无壁纸")
                .foregroundColor(.secondary)
            Button("重新加载") {
                Task { await load(reset: true) }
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
                Task { await load(reset: true) }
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
                Task { await load(reset: true) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func categoryChip(title: String, typeId: String?) -> some View {
        let selected = selectedTypeId == typeId
        return Button(title) {
            guard selectedTypeId != typeId else { return }
            selectedTypeId = typeId
            Task { await load(reset: true) }
        }
        .font(.subheadline)
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(selected ? Color.accentColor : Color.gray.opacity(0.15))
        .foregroundColor(selected ? .white : .primary)
        .cornerRadius(16)
    }

    // MARK: - 加载

    private func load(reset: Bool) async {
        if reset {
            guard !isLoading else { return }
            isLoading = true
        } else {
            guard !isLoadingMore, hasMore, !isLoading else { return }
            isLoadingMore = true
        }
        errorMessage = nil
        loadMoreFailed = false
        formatChanged = false
        let targetPage = reset ? 1 : page + 1
        // 400 这类偶发失败（站方限流/抖动）先重试 2 次再报错：
        // 真机上翻到第 2 页曾报过一次 400，但同样的请求这边实测
        // 第 1/2/3 页都返回 200，说明不是翻页参数的问题。
        var lastError: Error?
        for attempt in 1...3 {
            do {
                let result = try await HaoAPI.fetchWallpapers(
                    page: targetPage,
                    sortType: sortType,
                    wpType: kind.wpType,
                    typeId: selectedTypeId
                )
                if reset {
                    items = result.list
                } else {
                    items.append(contentsOf: result.list)
                }
                page = targetPage
                totalPages = result.pages ?? targetPage
                isLoading = false
                isLoadingMore = false
                return
            } catch let error as APIError {
                if case .formatChanged = error {
                    formatChanged = true
                    isLoading = false
                    isLoadingMore = false
                    return
                }
                lastError = error
            } catch {
                lastError = error
            }
            if attempt < 3 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
        if reset {
            errorMessage = (lastError as? LocalizedError)?.errorDescription
                ?? lastError?.localizedDescription
        } else {
            // 翻页失败不丢已有内容，只在底部给一个重试按钮。
            loadMoreFailed = true
        }
        isLoading = false
        isLoadingMore = false
    }
}
