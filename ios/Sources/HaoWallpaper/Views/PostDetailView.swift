import SwiftUI

/// 帖子详情：标题、作者行（关注）、图片（点按全屏看图）、数据行、
/// AI 介绍、所属板块 chips、帖子评论。
/// 没有自己的 NavigationStack，靠祖先（ForumView）的栈。
struct PostDetailView: View {
    let codeId: String

    @EnvironmentObject private var authStore: AuthStore

    @State private var dto: PostDTO? = nil
    @State private var isLoading = false
    @State private var errorMessage: String? = nil

    @State private var comments: [PostComment] = []
    @State private var commentsFailed = false

    @State private var isFollowing: Bool? = nil
    @State private var isTogglingFollow = false
    @State private var showLogin = false
    @State private var alertMessage: String? = nil

    @State private var showViewer = false
    @State private var viewerIndex = 0

    private var data: PostData? { dto?.postsData }

    var body: some View {
        Group {
            if isLoading, dto == nil {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage, dto == nil {
                errorView(message: errorMessage)
            } else if let dto, let data {
                contentView(dto: dto, data: data)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle(data?.postsTitle ?? "帖子详情")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await load()
        }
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
        .fullScreenCover(isPresented: $showViewer) {
            imageViewer
        }
    }

    // MARK: - 内容

    private func contentView(dto: PostDTO, data: PostData) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(data.postsTitle ?? "无标题帖子")
                    .font(.title3)
                    .fontWeight(.bold)
                if let createTime = data.createTime, !createTime.isEmpty {
                    Text(createTime)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                if let author = dto.userData {
                    authorRow(author: author)
                }

                // 图片：每张点按全屏看图。
                if !data.imgData.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(Array(data.imgData.enumerated()), id: \.offset) { index, image in
                            VStack(alignment: .leading, spacing: 4) {
                                RemoteImageView(url: croppingURL(image.fileId))
                                    .frame(maxWidth: .infinity)
                                    .aspectRatio(contentMode: .fit)
                                    .cornerRadius(12)
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        viewerIndex = index
                                        showViewer = true
                                    }
                                if let desc = image.desc, !desc.isEmpty {
                                    Text(desc)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                    }
                }

                // 数据行：浏览 / 下载 / 点赞 / 收藏。
                HStack(spacing: 16) {
                    if let lookCount = data.lookCount {
                        Text("浏览 \(lookCount)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    if let downloads = data.downloads {
                        Text("下载 \(downloads)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    if let postsLikeCount = data.postsLikeCount {
                        Text("点赞 \(postsLikeCount)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    if let postsFavorCount = data.postsFavorCount {
                        Text("收藏 \(postsFavorCount)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                // AI 介绍：有值才显示。
                if let aiIntro = data.ai?.aiIntro, !aiIntro.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("AI 介绍")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Text(aiIntro)
                            .font(.subheadline)
                    }
                }

                // 正文。
                if let postContent = data.postContent, !postContent.isEmpty {
                    Text(postContent)
                        .font(.body)
                }

                // 所属板块 chips。
                if !data.boards.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("所属板块")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(Array(data.boards.enumerated()), id: \.offset) { _, board in
                                    Text(board.name ?? board.slug ?? "板块")
                                        .font(.caption)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(Color.gray.opacity(0.15))
                                        .cornerRadius(14)
                                }
                            }
                        }
                    }
                }

                commentsSection(data: data)
            }
            .padding()
        }
        // iOS 26 悬浮 tab 栏会盖住底部内容，留出 88pt。
        .safeAreaInset(edge: .bottom) {
            Color.clear.frame(height: 88)
        }
    }

    /// 作者行：头像、名字、简介，右侧关注按钮。
    private func authorRow(author: PostAuthor) -> some View {
        HStack(spacing: 12) {
            RemoteImageView(url: croppingURL(author.userImg))
                .frame(width: 44, height: 44)
                .clipShape(Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(author.userName ?? "匿名用户")
                    .font(.subheadline)
                if let userBrief = author.userBrief, !userBrief.isEmpty {
                    Text(userBrief)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer()
            // 关注态查不到（未登录时还没查、登录后接口无此人、是自己）时，
            // 未登录显示「关注」（点按弹登录页），登录后不显示按钮。
            if let following = isFollowing {
                Button {
                    Task { await toggleFollow() }
                } label: {
                    Text(following ? "已关注" : "关注")
                }
                .buttonStyle(.bordered)
                .disabled(isTogglingFollow)
            } else if !authStore.isLoggedIn {
                Button("关注") {
                    showLogin = true
                }
                .buttonStyle(.bordered)
            }
        }
    }

    /// 帖子评论：失败显示「评论暂不可用」，不阻塞正文。
    private func commentsSection(data: PostData) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("评论")
                    .font(.headline)
                if let commentCount = data.commentCount {
                    Text("（\(commentCount)）")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
            }
            if commentsFailed {
                Text("评论暂不可用")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            } else if comments.isEmpty {
                Text("暂无评论")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            } else {
                ForEach(Array(comments.enumerated()), id: \.offset) { _, comment in
                    commentRow(comment: comment)
                    Divider()
                }
            }
        }
    }

    private func commentRow(comment: PostComment) -> some View {
        HStack(alignment: .top, spacing: 10) {
            RemoteImageView(url: croppingURL(comment.userImg))
                .frame(width: 36, height: 36)
                .clipShape(Circle())
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(comment.userName ?? "匿名用户")
                        .font(.subheadline)
                    Spacer()
                    if let createTime = comment.createTime, !createTime.isEmpty {
                        Text(createTime)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
                if let content = comment.content, !content.isEmpty {
                    Text(content)
                        .font(.subheadline)
                }
                HStack(spacing: 12) {
                    if let likeCount = comment.likeCount {
                        Text("点赞 \(likeCount)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    if let answerCount = comment.answerCount, answerCount > 0 {
                        Text("回复 \(answerCount)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    /// 全屏看图：左右滑动切图，点「完成」关闭。
    private var imageViewer: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            if let data, !data.imgData.isEmpty {
                TabView(selection: $viewerIndex) {
                    ForEach(Array(data.imgData.enumerated()), id: \.offset) { index, image in
                        RemoteImageView(url: croppingURL(image.fileId))
                            .aspectRatio(contentMode: .fit)
                            .tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .automatic))
            }
            Button("完成") {
                showViewer = false
            }
            .buttonStyle(.bordered)
            .tint(.white)
            .padding()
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

    // MARK: - 加载

    private func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        errorMessage = nil
        do {
            let response = try await HaoAPI.fetchPostDetail(codeId: codeId)
            guard let fetched = response.postsDTO, fetched.postsData != nil else {
                errorMessage = "帖子内容为空"
                return
            }
            dto = fetched
            if let ptId = fetched.ptId {
                await HaoAPI.recordPostView(ptId: ptId)
            }
            await loadComments(ptId: fetched.ptId)
            await loadFollowState()
        } catch let error as APIError {
            errorMessage = error.errorDescription
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadComments(ptId: Int?) async {
        guard let ptId else {
            commentsFailed = true
            return
        }
        do {
            comments = try await HaoAPI.fetchPostComments(dataId: ptId)
        } catch {
            commentsFailed = true
        }
    }

    /// 登录时查作者关注态（跟 DetailView 同一套写法）：
    /// 未登录 / 无作者 id / 接口无此人 / 是自己时不显示按钮。
    private func loadFollowState() async {
        guard authStore.isLoggedIn,
              let author = dto?.userData,
              let userId = author.postsUserId, !userId.isEmpty,
              let states = try? await HaoAPI.fetchViewerUserStates(ids: [userId]),
              let state = states[userId],
              let followed = state.followed,
              state.isSelf != true
        else { return }
        isFollowing = followed
    }

    private func toggleFollow() async {
        guard let userId = dto?.userData?.postsUserId, !userId.isEmpty else { return }
        guard authStore.isLoggedIn else {
            showLogin = true
            return
        }
        guard !isTogglingFollow else { return }
        isTogglingFollow = true
        defer { isTogglingFollow = false }
        do {
            let result = try await HaoAPI.toggleUserFollow(
                userId: userId, active: !(isFollowing ?? false)
            )
            isFollowing = result.active
        } catch let error as APIError {
            if case .notLoggedIn = error {
                authStore.logout()
                alertMessage = "登录已过期，请重新登录"
                showLogin = true
            } else {
                alertMessage = error.errorDescription
            }
        } catch {
            alertMessage = "关注失败：\(error.localizedDescription)"
        }
    }
}
