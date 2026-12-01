import SwiftUI

/// 板块列表：fetchBoardList 的 categories。
/// 没有自己的 NavigationStack，靠祖先（ForumView）的栈解析
/// .navigationDestination(for: ForumBoardTarget.self)。
struct BoardListView: View {
    @State private var categories: [ForumBoard] = []
    @State private var isLoading = false
    @State private var errorMessage: String? = nil

    var body: some View {
        Group {
            if isLoading, categories.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage, categories.isEmpty {
                errorView(message: errorMessage)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(categories.enumerated()), id: \.offset) { _, board in
                            boardRow(board: board)
                            Divider()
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
        .navigationTitle("板块")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await load()
        }
    }

    @ViewBuilder
    private func boardRow(board: ForumBoard) -> some View {
        let row = HStack(spacing: 12) {
            RemoteImageView(url: coverTierURL(board.coverTiers))
                .frame(width: 64, height: 64)
                .cornerRadius(8)
            VStack(alignment: .leading, spacing: 4) {
                Text(board.name ?? "未命名板块")
                    .font(.subheadline)
                    .lineLimit(1)
                if let subtitle = board.subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                HStack(spacing: 12) {
                    if let posts = board.posts {
                        Text("帖子 \(posts)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    if let todayNew = board.todayNew {
                        Text("今日新增 \(todayNew)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }
            Spacer()
        }
        .contentShape(Rectangle())
        .padding(.vertical, 8)
        if let slug = board.slug, !slug.isEmpty {
            NavigationLink(value: ForumBoardTarget(slug: slug)) {
                row
            }
            .buttonStyle(.plain)
        } else {
            row
        }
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
                Task { await load() }
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        errorMessage = nil
        do {
            categories = try await HaoAPI.fetchBoardList().categories
        } catch let error as APIError {
            errorMessage = error.errorDescription
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// 板块页：顶部封面 + 名字 + 副标题 + intro + 帖子数 / 今日新增 / 关注数，
/// 下方子板块网格，点按进子板块的 BoardView（ForumBoardTarget 跳转）。
/// v2.1（G19/G20）：订阅 / 取消订阅按钮（forumBoard/follow|unfollow +
/// viewer 关注态），「查看本板块帖子」进帖子列表（getPostsList + board 参数）。
/// 没有自己的 NavigationStack，靠祖先的栈。
struct BoardView: View {
    let slug: String

    @EnvironmentObject private var authStore: AuthStore

    @State private var board: ForumBoard? = nil
    @State private var isLoading = false
    @State private var errorMessage: String? = nil

    @State private var isFollowing: Bool? = nil
    @State private var followers: Int? = nil
    @State private var isTogglingFollow = false
    @State private var showLogin = false
    @State private var alertMessage: String? = nil

    var body: some View {
        Group {
            if isLoading, board == nil {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage, board == nil {
                errorView(message: errorMessage)
            } else if let board {
                contentView(board: board)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle(board?.name ?? "板块")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showLogin) {
            WeChatLoginView()
        }
        .alert(
            "提示",
            isPresented: Binding(
                get: { alertMessage != nil },
                set: { if !$0 { alertMessage = nil } }
            )
        ) {
            Button("好", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
        .task {
            await load()
            await loadViewer()
            await HaoAPI.markBoardSeen(slug: slug)
        }
    }

    private func contentView(board: ForumBoard) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                RemoteImageView(url: coverTierURL(board.coverTiers))
                    .frame(maxWidth: .infinity)
                    .aspectRatio(16.0 / 9.0, contentMode: .fill)
                    .clipped()
                    .cornerRadius(12)

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(board.name ?? "未命名板块")
                            .font(.headline)
                        Spacer()
                        if let following = isFollowing {
                            Button {
                                Task { await toggleFollow() }
                            } label: {
                                Text(following ? "已订阅" : "订阅")
                            }
                            .buttonStyle(.bordered)
                            .disabled(isTogglingFollow)
                        } else if !authStore.isLoggedIn {
                            Button("订阅") {
                                showLogin = true
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    if let subtitle = board.subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    if let intro = board.intro, !intro.isEmpty {
                        Text(intro)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    HStack(spacing: 16) {
                        if let posts = board.posts {
                            Text("帖子 \(posts)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        if let todayNew = board.todayNew {
                            Text("今日新增 \(todayNew)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        if let followers = followers ?? board.followers {
                            Text("关注 \(followers)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }

                // 本板块帖子（G20）：进帖子列表（board 参数）。
                NavigationLink {
                    ForumPostsListView(initialBoard: slug)
                } label: {
                    HStack {
                        Text("查看本板块帖子")
                            .font(.subheadline)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if !board.children.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("子板块")
                            .font(.headline)
                        LazyVGrid(
                            columns: [
                                GridItem(.flexible(), spacing: 12),
                                GridItem(.flexible(), spacing: 12),
                            ],
                            spacing: 12
                        ) {
                            ForEach(Array(board.children.enumerated()), id: \.offset) { _, child in
                                childCell(child: child)
                            }
                        }
                    }
                }
            }
            .padding()
        }
        // iOS 26 悬浮 tab 栏会盖住底部内容，留出 88pt。
        .safeAreaInset(edge: .bottom) {
            Color.clear.frame(height: 88)
        }
    }

    @ViewBuilder
    private func childCell(child: ForumBoardChild) -> some View {
        let cell = VStack(alignment: .leading, spacing: 6) {
            RemoteImageView(url: coverTierURL(child.coverTiers))
                .frame(maxWidth: .infinity)
                .aspectRatio(16.0 / 9.0, contentMode: .fill)
                .clipped()
                .cornerRadius(8)
            Text(child.name ?? "未命名板块")
                .font(.subheadline)
                .lineLimit(1)
            if let subtitle = child.subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            if let posts = child.posts {
                Text("帖子 \(posts)")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .contentShape(Rectangle())
        if let slug = child.slug, !slug.isEmpty {
            NavigationLink(value: ForumBoardTarget(slug: slug)) {
                cell
            }
            .buttonStyle(.plain)
        } else {
            cell
        }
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
                Task { await load() }
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        errorMessage = nil
        do {
            board = try await HaoAPI.fetchBoardDetail(slug: slug)
        } catch let error as APIError {
            errorMessage = error.errorDescription
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// 板块关注态（G19）：viewer 接口；失败不显示按钮，不报错。
    private func loadViewer() async {
        guard let state = try? await HaoAPI.fetchBoardViewer(slug: slug) else { return }
        isFollowing = state.following
        followers = state.followers
    }

    private func toggleFollow() async {
        guard authStore.isLoggedIn else {
            showLogin = true
            return
        }
        guard !isTogglingFollow else { return }
        isTogglingFollow = true
        defer { isTogglingFollow = false }
        do {
            let result = try await HaoAPI.toggleBoardFollow(slug: slug, active: !(isFollowing ?? false))
            isFollowing = result.following
            followers = result.followers
        } catch let error as APIError {
            if case .notLoggedIn = error {
                authStore.logout()
                alertMessage = "登录已过期，请重新登录"
                showLogin = true
            } else {
                alertMessage = error.errorDescription
            }
        } catch {
            alertMessage = "订阅失败：\(error.localizedDescription)"
        }
    }
}
