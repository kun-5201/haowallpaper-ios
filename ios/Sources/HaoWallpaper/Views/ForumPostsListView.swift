import SwiftUI

/// 论坛帖子列表（G21/G30）：排序（随机/最新/新帖/热帖）+ 类型筛选（分享/日常/求助）
/// + 关注流 + 帖子搜索（selSearchList 联想）+ 发布入口。
/// 匿名调返回 305 时显示登录提示而不是报错。
/// 没有自己的 NavigationStack，靠祖先的栈；内部声明 ForumPostTarget /
/// UserProfileTarget 的目的地。
struct ForumPostsListView: View {
    var initialSearch: String? = nil
    var initialBoard: String? = nil
    var initialSortType: Int = 240
    var initialPostsType: Int? = nil

    @EnvironmentObject private var authStore: AuthStore

    @State private var posts: [ForumPostListItem] = []
    @State private var page = 1
    @State private var hasMore = true
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var errorMessage: String? = nil
    @State private var needsLogin = false
    @State private var didLoad = false

    @State private var sortType: Int = 240
    @State private var postsType: Int? = nil
    @State private var followMode = false
    @State private var searchText: String = ""
    @State private var appliedSearch: String = ""
    @State private var suggestions: [String] = []
    @State private var suggestionTask: Task<Void, Never>? = nil

    @State private var showPublish = false
    @State private var showLogin = false

    private var boardTitle: String? {
        initialBoard.map { "板块 \($0)" }
    }

    var body: some View {
        VStack(spacing: 0) {
            controlsView
            Divider()
            listView
        }
        .navigationTitle(boardTitle ?? "帖子列表")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    if authStore.isLoggedIn {
                        showPublish = true
                    } else {
                        showLogin = true
                    }
                } label: {
                    Label("发布", systemImage: "square.and.pencil")
                }
            }
        }
        .navigationDestination(for: ForumPostTarget.self) { target in
            PostDetailView(codeId: target.codeId)
        }
        .navigationDestination(for: UserProfileTarget.self) { target in
            UserProfileView(uid: target.uid, name: target.name)
        }
        .sheet(isPresented: $showPublish) {
            IssuePostView()
        }
        .sheet(isPresented: $showLogin) {
            WeChatLoginView()
        }
        .task {
            if !didLoad {
                didLoad = true
                sortType = initialSortType
                postsType = initialPostsType
                searchText = initialSearch ?? ""
                appliedSearch = initialSearch ?? ""
                await load(page: 1)
            }
        }
        .onChange(of: searchText) { _ in
            suggestionTask?.cancel()
            guard !searchText.isEmpty else {
                suggestions = []
                return
            }
            suggestionTask = Task {
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard !Task.isCancelled else { return }
                suggestions = (try? await HaoAPI.fetchPostSearchSuggestions(keyword: searchText)) ?? []
            }
        }
    }

    // MARK: - 控制区

    private var controlsView: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                HStack {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(.secondary)
                    TextField("搜帖子", text: $searchText)
                        .textInputAutocapitalization(.never)
                        .onSubmit {
                            appliedSearch = searchText
                            Task { await load(page: 1) }
                        }
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                            appliedSearch = ""
                            Task { await load(page: 1) }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(8)
                .background(Color.gray.opacity(0.12))
                .cornerRadius(10)
            }

            if !suggestions.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(suggestions, id: \.self) { suggestion in
                        Button {
                            searchText = suggestion
                            appliedSearch = suggestion
                            suggestions = []
                            Task { await load(page: 1) }
                        } label: {
                            Text(suggestion)
                                .font(.subheadline)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.plain)
                        Divider()
                    }
                }
                .padding(.horizontal, 4)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    sortChip(title: "最新", value: 240)
                    sortChip(title: "随机", value: 1)
                    sortChip(title: "新帖", value: 2)
                    sortChip(title: "热帖", value: 3)
                    Divider()
                        .frame(height: 20)
                    typeChip(title: "全部", value: nil)
                    typeChip(title: "分享", value: 1)
                    typeChip(title: "日常", value: 2)
                    typeChip(title: "求助", value: 3)
                    Divider()
                        .frame(height: 20)
                    Button {
                        followMode.toggle()
                        Task { await load(page: 1) }
                    } label: {
                        Text(followMode ? "只看关注 ✓" : "只看关注")
                            .font(.caption)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(followMode ? Color.accentColor.opacity(0.2) : Color.gray.opacity(0.15))
                            .cornerRadius(12)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    private func sortChip(title: String, value: Int) -> some View {
        Button {
            guard sortType != value else { return }
            sortType = value
            Task { await load(page: 1) }
        } label: {
            Text(title)
                .font(.caption)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(sortType == value ? Color.accentColor.opacity(0.2) : Color.gray.opacity(0.15))
                .cornerRadius(12)
        }
        .buttonStyle(.plain)
    }

    private func typeChip(title: String, value: Int?) -> some View {
        Button {
            guard postsType != value else { return }
            postsType = value
            Task { await load(page: 1) }
        } label: {
            Text(title)
                .font(.caption)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(postsType == value ? Color.accentColor.opacity(0.2) : Color.gray.opacity(0.15))
                .cornerRadius(12)
        }
        .buttonStyle(.plain)
    }

    // MARK: - 列表

    private var listView: some View {
        Group {
            if isLoading, posts.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if needsLogin, posts.isEmpty {
                LoginRequiredView(message: "帖子列表需要登录后查看")
            } else if let errorMessage, posts.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.largeTitle)
                        .foregroundColor(.secondary)
                    Text(errorMessage)
                        .multilineTextAlignment(.center)
                        .foregroundColor(.secondary)
                        .padding(.horizontal)
                    Button("重试") {
                        Task { await load(page: 1) }
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if posts.isEmpty {
                Text("暂无帖子")
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(posts) { post in
                            postRow(post: post)
                                .onAppear {
                                    if post.id == posts.last?.id {
                                        Task { await loadMore() }
                                    }
                                }
                            Divider()
                        }
                        if isLoadingMore {
                            HStack {
                                Spacer()
                                ProgressView()
                                Spacer()
                            }
                            .padding(.vertical, 12)
                        } else if !hasMore {
                            Text("没有更多帖子")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.vertical, 12)
                        }
                    }
                    .padding(.horizontal)
                }
                // iOS 26 悬浮 tab 栏会盖住底部内容，留出 88pt。
                .safeAreaInset(edge: .bottom) {
                    Color.clear.frame(height: 88)
                }
            }
        }
    }

    private func postRow(post: ForumPostListItem) -> some View {
        let row = HStack(spacing: 12) {
            if let fileId = post.coverFileId {
                RemoteImageView(url: croppingURL(fileId))
                    .frame(width: 64, height: 64)
                    .cornerRadius(8)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(post.postsTypeLabel)
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.15))
                        .cornerRadius(6)
                    Text(post.postsTitle ?? "无标题")
                        .font(.subheadline)
                        .lineLimit(2)
                }
                HStack(spacing: 12) {
                    if let userName = post.userName, !userName.isEmpty {
                        Text(userName)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                    if let commentCount = post.commentCount {
                        Text("评论 \(commentCount)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    if let likeCount = post.postsLikeCount {
                        Text("点赞 \(likeCount)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    if let lookCount = post.lookCount {
                        Text("浏览 \(lookCount)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                if let createTime = post.createTime, !createTime.isEmpty {
                    Text(createTime)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
            Spacer()
        }
        .contentShape(Rectangle())
        .padding(.vertical, 10)
        if let codeId = post.codeId, !codeId.isEmpty {
            return AnyView(
                NavigationLink(value: ForumPostTarget(codeId: codeId)) {
                    row
                }
                .buttonStyle(.plain)
            )
        }
        return AnyView(row)
    }

    // MARK: - 加载

    private func load(page targetPage: Int) async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        needsLogin = false
        defer { isLoading = false }
        do {
            let result = try await HaoAPI.fetchForumPostsList(
                page: targetPage,
                search: appliedSearch.isEmpty ? nil : appliedSearch,
                sortType: sortType,
                postsType: postsType,
                board: initialBoard,
                followMode: followMode
            )
            if targetPage == 1 {
                posts = result.list
            } else {
                posts.append(contentsOf: result.list)
            }
            page = targetPage
            hasMore = result.hasMore ?? !result.list.isEmpty
        } catch let error as APIError {
            // 305（HTTP 305 或信封 status 305）= 未登录或登录已过期：
            // 显示登录提示而不是报错。
            let message = error.errorDescription ?? ""
            switch error {
            case .httpStatusMessage(let code, _), .httpStatus(let code)
                where code == 305:
                needsLogin = true
            case .serverError:
                if message.contains("登录") || message.contains("过期") {
                    needsLogin = true
                } else {
                    errorMessage = error.errorDescription
                }
            default:
                errorMessage = error.errorDescription
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadMore() async {
        guard hasMore, !isLoadingMore, !isLoading else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        await load(page: page + 1)
    }
}
