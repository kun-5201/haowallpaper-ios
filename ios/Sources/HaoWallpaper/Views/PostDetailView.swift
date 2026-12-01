import SwiftUI

/// 帖子详情：标题、作者行（关注）、图片（点按全屏看图）、数据行、
/// AI 介绍、所属板块 chips、帖子评论。
/// 没有自己的 NavigationStack，靠祖先（ForumView）的栈。
struct PostDetailView: View {
    let codeId: String

    @EnvironmentObject private var authStore: AuthStore

    @State private var dto: PostDTO? = nil
    @State private var response: PostDetailResponse? = nil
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

    // 点赞 / 收藏（G3）：本地乐观更新，服务端返回为准。
    @State private var liked = false
    @State private var favorited = false
    @State private var likeDelta = 0
    @State private var favorDelta = 0
    @State private var isTogglingLike = false
    @State private var isTogglingFavor = false

    // 发评论 / 回复（G2）。
    @State private var composerText = ""
    @State private var replyTarget: PostComment? = nil
    @State private var isSendingComment = false
    @State private var commentError: String? = nil

    // 评论点赞 / 举报 / 删除（G24）。
    @State private var likedCommentIds: Set<String> = []
    @State private var commentLikeDelta: [String: Int] = [:]
    @State private var reportTarget: PostComment? = nil
    @State private var showReportPost = false
    @State private var deleteTarget: PostComment? = nil
    @State private var isActing = false

    @State private var showHelpIssue = false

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
        .sheet(isPresented: $showHelpIssue) {
            if let ptId = dto?.ptId {
                IssuePostView(helpPtId: ptId)
            }
        }
        .sheet(item: $reportTarget) { comment in
            ReportSheet(
                target: .comment(source: 1, commentId: comment.pctId ?? ""),
                reportType: 2
            )
        }
        .sheet(isPresented: $showReportPost) {
            if let ptId = dto?.ptId {
                ReportSheet(target: .post(ptId: ptId), reportType: 1)
            }
        }
        .alert(
            "确认删除",
            isPresented: Binding(
                get: { deleteTarget != nil },
                set: { if !$0 { deleteTarget = nil } }
            ),
            presenting: deleteTarget
        ) { comment in
            Button("删除", role: .destructive) {
                Task { await deleteComment(comment: comment) }
            }
            Button("取消", role: .cancel) {}
        } message: { _ in
            Text("确定删除这条评论吗？删除后不可恢复。")
        }
        .navigationDestination(for: WallpaperItem.self) { item in
            DetailView(item: item)
        }
        .navigationDestination(for: UserProfileTarget.self) { target in
            UserProfileView(uid: target.uid, name: target.name)
        }
        .navigationDestination(for: ForumBoardTarget.self) { target in
            BoardView(slug: target.slug)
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
                    Text("点赞 \((data.postsLikeCount ?? 0) + likeDelta)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text("收藏 \((data.postsFavorCount ?? 0) + favorDelta)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                // 点赞 / 收藏按钮（G3）。
                HStack(spacing: 12) {
                    Button {
                        Task { await toggleLike() }
                    } label: {
                        HStack {
                            if isTogglingLike { ProgressView() }
                            Image(systemName: liked ? "hand.thumbsup.fill" : "hand.thumbsup")
                            Text(liked ? "已点赞" : "点赞")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .foregroundColor(liked ? .accentColor : .primary)
                    .disabled(isTogglingLike)

                    Button {
                        Task { await toggleFavorite() }
                    } label: {
                        HStack {
                            if isTogglingFavor { ProgressView() }
                            Image(systemName: favorited ? "star.fill" : "star")
                            Text(favorited ? "已收藏" : "收藏")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .foregroundColor(favorited ? .orange : .primary)
                    .disabled(isTogglingFavor)

                    Button("举报") {
                        showReportPost = true
                    }
                    .buttonStyle(.bordered)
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

                // 所属板块 chips：点按进板块页。
                if !data.boards.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("所属板块")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(Array(data.boards.enumerated()), id: \.offset) { _, board in
                                    if let slug = board.slug, !slug.isEmpty {
                                        NavigationLink(value: ForumBoardTarget(slug: slug)) {
                                            Text(board.name ?? slug)
                                                .font(.caption)
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 6)
                                                .background(Color.gray.opacity(0.15))
                                                .cornerRadius(14)
                                        }
                                        .buttonStyle(.plain)
                                    } else {
                                        Text(board.name ?? "板块")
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
                }

                // 求助流（G23）：求助帖的获助壁纸 + 给求助帖传图入口。
                if data.postsType == 3, !data.helpImgData.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("获助壁纸如下")
                            .font(.headline)
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                            ForEach(Array(data.helpImgData.enumerated()), id: \.offset) { _, helpItem in
                                if let wtId = helpItem.wtId {
                                    NavigationLink(value: WallpaperItem(
                                        wtId: wtId,
                                        type: helpItem.type ?? 0,
                                        fileId: helpItem.fileId,
                                        labelList: helpItem.labels
                                    )) {
                                        RemoteImageView(url: croppingURL(helpItem.fileId))
                                            .aspectRatio(9.0 / 16.0, contentMode: .fill)
                                            .clipped()
                                            .cornerRadius(8)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        Button {
                            if authStore.isLoggedIn {
                                showHelpIssue = true
                            } else {
                                showLogin = true
                            }
                        } label: {
                            Label("给求助帖传图", systemImage: "photo.on.rectangle.angled")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                }

                // 作者其他帖子（G23）。
                if let otherPosts = response?.repUserPostsDataDTO, !otherPosts.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("作者其他帖子")
                            .font(.headline)
                        ForEach(Array(otherPosts.enumerated()), id: \.offset) { _, post in
                            let row = HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(post.postsTitle ?? "无标题")
                                        .font(.subheadline)
                                        .lineLimit(2)
                                    HStack(spacing: 12) {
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
                                    }
                                }
                                Spacer()
                            }
                            .contentShape(Rectangle())
                            if let codeId = post.codeId, !codeId.isEmpty {
                                NavigationLink(value: ForumPostTarget(codeId: codeId)) {
                                    row
                                }
                                .buttonStyle(.plain)
                            } else {
                                row
                            }
                            Divider()
                        }
                    }
                }

                // 作者热门壁纸（G23）。
                if let topWallpapers = response?.repUserTopWapDTO, !topWallpapers.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("作者热门壁纸")
                            .font(.headline)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(topWallpapers) { wallpaper in
                                    NavigationLink(value: wallpaper) {
                                        WallpaperCardView(item: wallpaper, kind: .tall)
                                            .frame(width: 120)
                                    }
                                    .buttonStyle(.plain)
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

    /// 作者行：头像、名字、简介，右侧关注按钮。名字可点进他人主页。
    private func authorRow(author: PostAuthor) -> some View {
        HStack(spacing: 12) {
            AvatarImage(fileId: author.userImg, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                if let uid = author.postsUserId, !uid.isEmpty {
                    NavigationLink(value: UserProfileTarget(uid: uid, name: author.userName)) {
                        Text(author.userName ?? "匿名用户")
                            .font(.subheadline)
                    }
                    .buttonStyle(.plain)
                } else {
                    Text(author.userName ?? "匿名用户")
                        .font(.subheadline)
                }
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
    /// 发评论 / 回复（G2）、点赞 / 举报 / 删除（G24）都在这里。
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

            // 发评论框。
            VStack(alignment: .leading, spacing: 6) {
                if let replyTarget {
                    HStack {
                        Text("回复 @\(replyTarget.userName ?? "匿名用户")")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Spacer()
                        Button("取消") {
                            self.replyTarget = nil
                        }
                        .font(.caption)
                    }
                }
                HStack(spacing: 8) {
                    TextField(replyTarget == nil ? "写下你的评论…" : "写下回复…", text: $composerText, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .lineLimit(1...4)
                    Button {
                        Task { await sendComment() }
                    } label: {
                        if isSendingComment { ProgressView() } else { Text("发送") }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isSendingComment || composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if let commentError {
                    Text(commentError)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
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
            AvatarImage(fileId: comment.userImg, size: 36)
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
                    Button {
                        Task { await toggleCommentLike(comment: comment) }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: (comment.pctId.map { likedCommentIds.contains($0) } ?? false) ? "hand.thumbsup.fill" : "hand.thumbsup")
                            Text("点赞 \((comment.likeCount ?? 0) + (comment.pctId.map { commentLikeDelta[$0] ?? 0 } ?? 0))")
                        }
                    }
                    .buttonStyle(.plain)
                    .foregroundColor((comment.pctId.map { likedCommentIds.contains($0) } ?? false) ? .accentColor : .secondary)
                    Button("回复") {
                        replyTarget = comment
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(.secondary)
                    if comment.uid == authStore.userCode {
                        Button("删除") {
                            deleteTarget = comment
                        }
                        .buttonStyle(.plain)
                        .foregroundColor(.red)
                    }
                    Button("举报") {
                        reportTarget = comment
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(.secondary)
                    if let answerCount = comment.answerCount, answerCount > 0 {
                        Text("回复 \(answerCount)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                .font(.caption)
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
            let fetchedResponse = try await HaoAPI.fetchPostDetail(codeId: codeId)
            guard let fetched = fetchedResponse.postsDTO, fetched.postsData != nil else {
                errorMessage = "帖子内容为空"
                return
            }
            response = fetchedResponse
            dto = fetched
            liked = fetched.postsData?.isLike ?? false
            favorited = fetched.postsData?.isFavor ?? false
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
            for comment in comments {
                if let id = comment.pctId, comment.isLike == true {
                    likedCommentIds.insert(id)
                }
            }
        } catch {
            commentsFailed = true
        }
    }

    // MARK: - 点赞 / 收藏 / 评论（G2/G3/G24）

    private func toggleLike() async {
        guard let ptId = dto?.ptId, !isTogglingLike else { return }
        guard authStore.isLoggedIn else {
            showLogin = true
            return
        }
        isTogglingLike = true
        defer { isTogglingLike = false }
        let newValue = !liked
        liked = newValue
        likeDelta += newValue ? 1 : -1
        do {
            let result = try await HaoAPI.togglePostLike(ptId: ptId, active: newValue)
            liked = result.active
            if result.active != newValue {
                likeDelta -= newValue ? 1 : -1
            }
        } catch {
            liked = !newValue
            likeDelta -= newValue ? 1 : -1
            alertMessage = (error as? LocalizedError)?.errorDescription ?? "点赞失败"
        }
    }

    private func toggleFavorite() async {
        guard let ptId = dto?.ptId, !isTogglingFavor else { return }
        guard authStore.isLoggedIn else {
            showLogin = true
            return
        }
        isTogglingFavor = true
        defer { isTogglingFavor = false }
        let newValue = !favorited
        favorited = newValue
        favorDelta += newValue ? 1 : -1
        do {
            let result = try await HaoAPI.togglePostFavorite(ptId: ptId, active: newValue)
            favorited = result.active
            if result.active != newValue {
                favorDelta -= newValue ? 1 : -1
            }
        } catch {
            favorited = !newValue
            favorDelta -= newValue ? 1 : -1
            alertMessage = (error as? LocalizedError)?.errorDescription ?? "收藏失败"
        }
    }

    private func sendComment() async {
        let text = composerText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isSendingComment else { return }
        guard authStore.isLoggedIn else {
            showLogin = true
            return
        }
        isSendingComment = true
        commentError = nil
        defer { isSendingComment = false }
        do {
            if let replyId = replyTarget?.pctId {
                try await HaoAPI.replyPostComment(dadId: replyId, content: text)
            } else if let ptId = dto?.ptId {
                try await HaoAPI.createPostComment(postsId: ptId, content: text)
            } else {
                return
            }
            composerText = ""
            replyTarget = nil
            await loadComments(ptId: dto?.ptId)
        } catch let error as APIError {
            if case .notLoggedIn = error {
                authStore.logout()
                showLogin = true
            } else {
                commentError = error.errorDescription
            }
        } catch {
            commentError = error.localizedDescription
        }
    }

    private func toggleCommentLike(comment: PostComment) async {
        guard let id = comment.pctId, !id.isEmpty else { return }
        guard authStore.isLoggedIn else {
            showLogin = true
            return
        }
        let currentlyLiked = likedCommentIds.contains(id)
        if currentlyLiked {
            likedCommentIds.remove(id)
            commentLikeDelta[id, default: 0] -= 1
        } else {
            likedCommentIds.insert(id)
            commentLikeDelta[id, default: 0] += 1
        }
        do {
            let result = try await HaoAPI.toggleCommentLike(commentId: id, active: !currentlyLiked)
            if result.active != !currentlyLiked {
                if currentlyLiked {
                    likedCommentIds.insert(id)
                    commentLikeDelta[id, default: 0] += 1
                } else {
                    likedCommentIds.remove(id)
                    commentLikeDelta[id, default: 0] -= 1
                }
            }
        } catch {
            if currentlyLiked {
                likedCommentIds.insert(id)
                commentLikeDelta[id, default: 0] += 1
            } else {
                likedCommentIds.remove(id)
                commentLikeDelta[id, default: 0] -= 1
            }
            alertMessage = (error as? LocalizedError)?.errorDescription ?? "点赞失败"
        }
    }

    private func deleteComment(comment: PostComment) async {
        guard let id = comment.pctId, !id.isEmpty, !isActing else { return }
        isActing = true
        defer { isActing = false }
        do {
            try await HaoAPI.deleteComment(source: 1, commentId: id)
            comments.removeAll { $0.pctId == id }
            deleteTarget = nil
        } catch let error as APIError {
            alertMessage = error.errorDescription
        } catch {
            alertMessage = error.localizedDescription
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
