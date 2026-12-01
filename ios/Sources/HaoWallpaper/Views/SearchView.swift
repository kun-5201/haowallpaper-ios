import SwiftUI

/// 搜索页：输入框调 selSearchList 拿联想词列表展示，点词调列表（lbName），
/// 结果用和宽屏一样的 2 列网格展示；无结果时空态 + 去原站搜按钮。
///
/// 注意：实测 wallpaperList 传 search:"猫" 返回 0 条、lbName:"猫" 也返回 0 条，
/// 所以搜索不假装精确：联想词可能搜不到结果，有结果就展示，没有就显示空态。
struct SearchView: View {
    @State private var keyword = ""
    @State private var suggestions: [String] = []
    @State private var results: [WallpaperItem] = []
    @State private var hasSearched = false
    @State private var activeTerm: String? = nil
    @State private var page = 1
    @State private var totalPages = 1
    @State private var isSearching = false
    @State private var isLoadingMore = false
    @State private var errorMessage: String? = nil
    @State private var formatChanged = false
    @State private var showSite = false
    @State private var suggestTask: Task<Void, Never>? = nil

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12),
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // 输入框
                HStack {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(.secondary)
                    TextField("搜壁纸标签，如：猫、风景", text: $keyword)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                        .submitLabel(.search)
                        .onSubmit {
                            let term = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !term.isEmpty else { return }
                            Task { await search(term: term, reset: true) }
                        }
                        .onChange(of: keyword) { newValue in
                            scheduleSuggestions(for: newValue)
                        }
                    if !keyword.isEmpty {
                        Button {
                            keyword = ""
                            suggestions = []
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(.secondary)
                        }
                    }
                }
                .padding(10)
                .background(Color.gray.opacity(0.12))
                .cornerRadius(10)
                .padding()

                if formatChanged {
                    formatChangedView
                } else if !hasSearched {
                    suggestionList
                } else if let errorMessage, results.isEmpty {
                    errorView(message: errorMessage)
                } else if results.isEmpty && !isSearching {
                    emptyResultsView
                } else {
                    resultsView
                }
            }
            .navigationTitle("搜索")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showSite) {
                WebViewSheet(url: URL(string: "https://haowallpaper.com/homeView")!, title: "原站搜索")
            }
        }
    }

    // MARK: - 联想词

    private var suggestionList: some View {
        List {
            Section {
                if suggestions.isEmpty {
                    Text("输入关键词，会显示站方联想词；点联想词开始搜索。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                } else {
                    ForEach(suggestions, id: \.self) { word in
                        Button(word) {
                            keyword = word
                            Task { await search(term: word, reset: true) }
                        }
                    }
                }
            } header: {
                Text("联想词")
            }
        }
        .listStyle(.plain)
    }

    // MARK: - 结果

    private var resultsView: some View {
        VStack(spacing: 0) {
            if let term = activeTerm {
                HStack {
                    Text("正在搜「\(term)」")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                    Button("换个词") {
                        hasSearched = false
                        results = []
                        activeTerm = nil
                    }
                    .font(.caption)
                }
                .padding(.horizontal)
                .padding(.bottom, 8)
            }
            ScrollView {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(results) { item in
                        NavigationLink(value: item) {
                            WallpaperCardView(item: item, kind: .wide)
                        }
                        .buttonStyle(.plain)
                        .onAppear {
                            if item == results.last {
                                Task {
                                    if let activeTerm {
                                        await search(term: activeTerm, reset: false)
                                    }
                                }
                            }
                        }
                    }
                    if isLoadingMore {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .gridCellColumns(columns.count)
                    }
                }
                .padding(.horizontal)
                .padding(.bottom)
            }
            // iOS 26 悬浮 tab 栏会盖住最后一行，底部留出 88pt。
            .safeAreaInset(edge: .bottom) {
                Color.clear.frame(height: 88)
            }
            .refreshable {
                if let activeTerm {
                    await search(term: activeTerm, reset: true)
                }
            }
            .navigationDestination(for: WallpaperItem.self) { item in
                DetailView(item: item)
            }
        }
    }

    private var emptyResultsView: some View {
        VStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .font(.largeTitle)
                .foregroundColor(.secondary)
            Text("没有找到相关壁纸")
                .foregroundColor(.secondary)
            Text("站方按标签匹配，部分词可能搜不到结果，可以去原站搜。")
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
            Button("去原站搜") {
                showSite = true
            }
            .buttonStyle(.borderedProminent)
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
                if let activeTerm {
                    Task { await search(term: activeTerm, reset: true) }
                }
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
            Button("去原站搜") {
                showSite = true
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 加载

    private func scheduleSuggestions(for text: String) {
        suggestTask?.cancel()
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            suggestions = []
            return
        }
        suggestTask = Task {
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            do {
                let words = try await HaoAPI.fetchSuggestions(keyword: trimmed)
                suggestions = words
            } catch {
                suggestions = []
            }
        }
    }

    private func search(term: String, reset: Bool) async {
        if reset {
            guard !isSearching else { return }
            isSearching = true
        } else {
            guard !isLoadingMore, page < totalPages, !isSearching else { return }
            isLoadingMore = true
        }
        errorMessage = nil
        formatChanged = false
        let targetPage = reset ? 1 : page + 1
        // 偶发失败（站方限流/抖动）先重试 2 次再报错，见列表页同款处理。
        var lastError: Error?
        for attempt in 1...3 {
            do {
                let result = try await HaoAPI.fetchWallpapers(
                    page: targetPage,
                    sortType: 3,
                    wpType: "1,2,3,4,5,6",
                    lbName: term
                )
                if reset {
                    results = result.list
                } else {
                    results.append(contentsOf: result.list)
                }
                page = targetPage
                totalPages = result.pages ?? targetPage
                activeTerm = term
                hasSearched = true
                isSearching = false
                isLoadingMore = false
                return
            } catch let error as APIError {
                if case .formatChanged = error {
                    formatChanged = true
                    isSearching = false
                    isLoadingMore = false
                    if reset { hasSearched = true }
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
        if let apiError = lastError as? APIError {
            errorMessage = apiError.errorDescription
        } else {
            errorMessage = lastError?.localizedDescription
        }
        if reset { hasSearched = true }
        isSearching = false
        isLoadingMore = false
    }
}
