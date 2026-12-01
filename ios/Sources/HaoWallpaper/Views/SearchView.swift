import PhotosUI
import SwiftUI

/// 搜索页：输入框调 selSearchList 拿联想词列表展示，点词调列表（lbName），
/// 结果用和宽屏一样的 2 列网格展示。
///
/// 注意：实测 wallpaperList 传 search:"猫" 返回 0 条、lbName:"猫" 也返回 0 条，
/// 所以搜索不假装精确：联想词可能搜不到结果，有结果就展示，没有就显示空态。
/// 无结果和接口格式变化都是原生提示，不跳原站。
///
/// 以图搜图（G6）：选一张图上传到 pictureSearch 拿 key，再按站方搜索页
/// 跳转逻辑用 imgSearch=key 检索，结果和关键词搜索一样分页展示。
struct SearchView: View {
    let initialKeyword: String?

    @State private var keyword: String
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
    @State private var suggestTask: Task<Void, Never>? = nil
    /// 以图搜图：上传后拿到的 key（pictureSearch 返回），以及用户选的那张图。
    @State private var activeImgSearch: String? = nil
    @State private var pictureSearchImage: UIImage? = nil
    @State private var pickerItem: PhotosPickerItem? = nil
    @State private var isUploadingPicture = false
    @State private var pictureError: String? = nil
    /// 搜索范围：1 宽屏、2 竖屏（跟原站一样按页搜）。
    /// 注意：wpType 传 "1,2,3,4,5,6" 这种组合值时站方会忽略搜索词、
    /// 直接返回全部（实测 total 24000），所以搜索只能传单个 wpType。
    @State private var searchScope = 1
    /// 当前搜索任务：新搜索取消上一次没跑完的，点了就有反应。
    @State private var searchTask: Task<Void, Never>? = nil
    @State private var searchID = 0

    init(initialKeyword: String? = nil) {
        self.initialKeyword = initialKeyword
        _keyword = State(initialValue: initialKeyword ?? "")
    }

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
                            requestSearch(term: term, reset: true)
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
                .padding(.horizontal)
                .padding(.top)

                // 搜索范围：跟原站一样，宽屏页只搜宽屏、竖屏页只搜竖屏。
                Picker("搜索范围", selection: $searchScope) {
                    Text("宽屏").tag(1)
                    Text("竖屏").tag(2)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.top, 8)
                .onChange(of: searchScope) { _ in
                    if let activeTerm {
                        requestSearch(term: activeTerm, reset: true)
                    } else if activeImgSearch != nil {
                        requestPictureSearch(reset: true)
                    }
                }

                // 以图搜图入口。
                HStack(spacing: 8) {
                    PhotosPicker(selection: $pickerItem, matching: .images) {
                        HStack {
                            if isUploadingPicture { ProgressView() }
                            Image(systemName: "photo.on.rectangle.angled")
                            Text("以图搜图")
                        }
                        .font(.subheadline)
                    }
                    .disabled(isUploadingPicture)
                    if let pictureError {
                        Text(pictureError)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                }
                .padding(.horizontal)
                .padding(.top, 8)
                .onChange(of: pickerItem) { _ in
                    Task { await uploadPicture() }
                }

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
            .task {
                // 带初始词进来时自动搜一次。
                if let initialKeyword {
                    let term = initialKeyword.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !term.isEmpty {
                        requestSearch(term: term, reset: true)
                    }
                }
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
                            requestSearch(term: word, reset: true)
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
            if let image = pictureSearchImage, activeImgSearch != nil {
                HStack(spacing: 10) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 48, height: 48)
                        .clipped()
                        .cornerRadius(8)
                    Text("以图搜图")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                    Button("清除") {
                        activeImgSearch = nil
                        pictureSearchImage = nil
                        hasSearched = false
                        results = []
                    }
                    .font(.caption)
                }
                .padding(.horizontal)
                .padding(.bottom, 8)
            } else if let term = activeTerm {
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
                                if let activeTerm {
                                    requestSearch(term: activeTerm, reset: false)
                                } else if activeImgSearch != nil {
                                    requestPictureSearch(reset: false)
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
                    await runSearch(term: activeTerm, reset: true)
                } else if activeImgSearch != nil {
                    await runPictureSearch(reset: true)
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
            Text("没有找到相关壁纸，站方按标签匹配，部分词可能搜不到结果")
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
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
                    requestSearch(term: activeTerm, reset: true)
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
            Text("接口格式变了，请等新版")
                .multilineTextAlignment(.center)
                .foregroundColor(.secondary)
                .padding(.horizontal)
            Button("重试") {
                if let activeTerm {
                    requestSearch(term: activeTerm, reset: true)
                } else {
                    formatChanged = false
                }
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

    /// 搜索点按入口：取消上一次没跑完的搜索、立刻开始新的。
    /// 关键词搜索开始时清掉以图搜图的 key（两者互斥）。
    private func requestSearch(term: String, reset: Bool) {
        activeImgSearch = nil
        pictureSearchImage = nil
        searchTask?.cancel()
        searchID += 1
        let id = searchID
        searchTask = Task {
            await searchPage(term: term, targetPage: reset ? 1 : page + 1, reset: reset, id: id)
        }
    }

    /// 下拉刷新用：跟上面同一套取消逻辑，但要等它跑完。
    private func runSearch(term: String, reset: Bool) async {
        searchTask?.cancel()
        searchID += 1
        let id = searchID
        let task = Task {
            await searchPage(term: term, targetPage: reset ? 1 : page + 1, reset: reset, id: id)
        }
        searchTask = task
        await task.value
    }

    /// 以图搜图：选图上传拿 key，再用 imgSearch=key 检索（跟关键词搜索同一套分页）。
    private func uploadPicture() async {
        guard let item = pickerItem,
              let data = try? await item.loadTransferable(type: Data.self),
              let uiImage = UIImage(data: data),
              let jpeg = uiImage.jpegData(compressionQuality: 0.9)
        else {
            pickerItem = nil
            return
        }
        pickerItem = nil
        pictureSearchImage = uiImage
        isUploadingPicture = true
        pictureError = nil
        defer { isUploadingPicture = false }
        do {
            let key = try await HaoAPI.pictureSearch(fileData: jpeg, filename: "search.jpg", mimeType: "image/jpeg")
            activeImgSearch = key
            activeTerm = nil
            requestPictureSearch(reset: true)
        } catch let error as APIError {
            pictureError = error.errorDescription
        } catch {
            pictureError = error.localizedDescription
        }
    }

    private func requestPictureSearch(reset: Bool) {
        searchTask?.cancel()
        searchID += 1
        let id = searchID
        searchTask = Task {
            await searchPage(term: "", targetPage: reset ? 1 : page + 1, reset: reset, id: id)
        }
    }

    private func runPictureSearch(reset: Bool) async {
        searchTask?.cancel()
        searchID += 1
        let id = searchID
        let task = Task {
            await searchPage(term: "", targetPage: reset ? 1 : page + 1, reset: reset, id: id)
        }
        searchTask = task
        await task.value
    }

    private func searchPage(term: String, targetPage: Int, reset: Bool, id: Int) async {
        if reset {
            isSearching = true
        } else {
            guard page < totalPages else { return }
            isLoadingMore = true
        }
        defer {
            if id == searchID {
                isSearching = false
                isLoadingMore = false
            }
        }
        errorMessage = nil
        formatChanged = false
        // 400/429 限流在 fetchEncrypted 里已经退避重试过，这里只调一次。
        do {
            let result = try await HaoAPI.fetchWallpapers(
                page: targetPage,
                sortType: 3,
                wpType: String(searchScope),
                lbName: term.isEmpty ? nil : term,
                imgSearch: activeImgSearch
            )
            guard id == searchID, !Task.isCancelled else { return }
            if reset {
                results = result.list
            } else {
                results.append(contentsOf: result.list)
            }
            page = targetPage
            totalPages = result.pages ?? targetPage
            if !term.isEmpty { activeTerm = term }
            hasSearched = true
        } catch is CancellationError {
            return
        } catch let error as APIError {
            guard id == searchID, !Task.isCancelled else { return }
            if case .formatChanged = error {
                formatChanged = true
                if reset { hasSearched = true }
                return
            }
            errorMessage = error.errorDescription
            if reset { hasSearched = true }
        } catch {
            guard id == searchID, !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
            if reset { hasSearched = true }
        }
    }
}
