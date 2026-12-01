import SwiftUI

/// 壁纸评论区（共用组件）：标题「评论（总数）」+ 热门 / 最新两档切换；
/// 每条显示头像、用户名、时间、内容、点赞数，置顶的带「置顶」小标，
/// 有回复的在下方缩进显示；加载更多用 nextCursor。
///
/// v2.1（G1）：发评论 / 回复（comment/create，clientRequestId=UUID）、
/// 点赞（wallpaper-comment-like）、置顶 / 删除（作者 / 本人）、举报
///（getReportType + comment/report）、折叠回复展开（comment/replies）。
struct CommentsView: View {
    let wtId: String

    @EnvironmentObject private var authStore: AuthStore

    @State private var sort = "hot"
    @State private var comments: [WallpaperComment] = []
    @State private var total: Int? = nil
    @State private var nextCursor: String? = nil
    @State private var uploaderId: String? = nil
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var errorMessage: String? = nil
    @State private var loadMoreError: String? = nil
    @State private var didLoad = false

    // 发评论 / 回复。
    @State private var composerText = ""
    @State private var replyTarget: WallpaperComment? = nil
    @State private var isSending = false
    @State private var sendError: String? = nil
    @State private var showLogin = false

    // 点赞（本地乐观更新：liked 集合 + 数量增减）。
    @State private var likedCommentIds: Set<String> = []
    @State private var likeDelta: [String: Int] = [:]

    // 置顶 / 删除 / 举报。
    @State private var reportTarget: WallpaperComment? = nil
    @State private var deleteTarget: WallpaperComment? = nil
    @State private var isActing = false
    @State private var actionError: String? = nil

    // 折叠回复展开。
    @State private var expandedReplies: [String: [WallpaperReply]] = [:]
    @State private var loadingReplies: Set<String> = []

    /// 我是这张壁纸的作者（能置顶评论）。
    private var isUploader: Bool {
        guard let uploaderId, let userCode = authStore.userCode else { return false }
        return uploaderId == userCode
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(total.map { "评论（\($0)）" } ?? "评论")
                    .font(.headline)
                Spacer()
                sortChip(title: "热门", value: "hot")
                sortChip(title: "最新", value: "new")
            }

            composerView

            if isLoading && comments.isEmpty {
                HStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
                .padding(.vertical, 8)
            } else if let errorMessage, comments.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(errorMessage)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    Button("重试") {
                        Task { await load() }
                    }
                    .buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else if comments.isEmpty {
                Text("暂无评论")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .padding(.vertical, 4)
            } else {
                ForEach(comments, id: \.id) { comment in
                    CommentRowView(
                        comment: comment,
                        isUploader: isUploader,
                        isMine: comment.uid == authStore.userCode,
                        liked: comment.id.map { likedCommentIds.contains($0) } ?? false,
                        likeDelta: comment.id.map { likeDelta[$0] ?? 0 } ?? 0,
                        expandedReplies: comment.id.map { expandedReplies[$0] ?? [] } ?? [],
                        isLoadingReplies: comment.id.map { loadingReplies.contains($0) } ?? false,
                        onLike: { Task { await toggleLike(comment: comment) } },
                        onReply: { replyTarget = comment },
                        onPin: { Task { await pin(comment: comment) } },
                        onDelete: { deleteTarget = comment },
                        onReport: { reportTarget = comment },
                        onExpandReplies: { Task { await expandReplies(comment: comment) } }
                    )
                    Divider()
                }

                if let loadMoreError {
                    Text(loadMoreError)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                if nextCursor != nil {
                    Button {
                        Task { await loadMore() }
                    } label: {
                        HStack {
                            if isLoadingMore { ProgressView() }
                            Text(isLoadingMore ? "加载中…" : "加载更多")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(isLoadingMore)
                } else {
                    Text("没有更多评论")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
            }

            if let actionError {
                Text(actionError)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .task {
            if !didLoad {
                didLoad = true
                await load()
            }
        }
        .sheet(isPresented: $showLogin) {
            WeChatLoginView()
        }
        .sheet(item: $reportTarget) { comment in
            ReportSheet(
                target: .comment(source: 2, commentId: comment.id ?? ""),
                reportType: 2
            )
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
                Task { await delete(comment: comment) }
            }
            Button("取消", role: .cancel) {}
        } message: { _ in
            Text("确定删除这条评论吗？删除后不可恢复。")
        }
    }

    // MARK: - 发评论

    private var composerView: some View {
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
                    Task { await send() }
                } label: {
                    if isSending { ProgressView() } else { Text("发送") }
                }
                .buttonStyle(.borderedProminent)
                .disabled(isSending || composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if let sendError {
                Text(sendError)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }

    private func send() async {
        let text = composerText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isSending else { return }
        guard authStore.isLoggedIn else {
            showLogin = true
            return
        }
        isSending = true
        sendError = nil
        defer { isSending = false }
        do {
            try await HaoAPI.createWallpaperComment(
                wtId: wtId, content: text, replyToId: replyTarget?.id
            )
            composerText = ""
            replyTarget = nil
            await load()
        } catch let error as APIError {
            if case .notLoggedIn = error {
                authStore.logout()
                showLogin = true
            } else {
                sendError = error.errorDescription
            }
        } catch {
            sendError = error.localizedDescription
        }
    }

    // MARK: - 点赞 / 置顶 / 删除 / 折叠回复

    private func toggleLike(comment: WallpaperComment) async {
        guard let id = comment.id, !id.isEmpty else { return }
        guard authStore.isLoggedIn else {
            showLogin = true
            return
        }
        let liked = likedCommentIds.contains(id)
        if liked {
            likedCommentIds.remove(id)
            likeDelta[id, default: 0] -= 1
        } else {
            likedCommentIds.insert(id)
            likeDelta[id, default: 0] += 1
        }
        do {
            let result = try await HaoAPI.toggleWallpaperCommentLike(commentId: id, active: !liked)
            if result.active != !liked {
                // 服务端没按预期走，回滚本地状态。
                if liked {
                    likedCommentIds.insert(id)
                    likeDelta[id, default: 0] += 1
                } else {
                    likedCommentIds.remove(id)
                    likeDelta[id, default: 0] -= 1
                }
            }
        } catch {
            // 失败回滚。
            if liked {
                likedCommentIds.insert(id)
                likeDelta[id, default: 0] += 1
            } else {
                likedCommentIds.remove(id)
                likeDelta[id, default: 0] -= 1
            }
            actionError = (error as? LocalizedError)?.errorDescription ?? "点赞失败"
        }
    }

    private func pin(comment: WallpaperComment) async {
        guard let id = comment.id, !id.isEmpty, !isActing else { return }
        guard authStore.isLoggedIn else {
            showLogin = true
            return
        }
        isActing = true
        actionError = nil
        defer { isActing = false }
        do {
            try await HaoAPI.pinWallpaperComment(commentId: id, pinned: !(comment.pinned ?? false))
            await load()
        } catch let error as APIError {
            actionError = error.errorDescription
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func delete(comment: WallpaperComment) async {
        guard let id = comment.id, !id.isEmpty, !isActing else { return }
        isActing = true
        actionError = nil
        defer { isActing = false }
        do {
            try await HaoAPI.deleteComment(source: 2, commentId: id)
            comments.removeAll { $0.id == id }
            deleteTarget = nil
        } catch let error as APIError {
            actionError = error.errorDescription
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func expandReplies(comment: WallpaperComment) async {
        guard let id = comment.id, !id.isEmpty else { return }
        guard expandedReplies[id] == nil, !loadingReplies.contains(id) else { return }
        loadingReplies.insert(id)
        defer { loadingReplies.remove(id) }
        do {
            let replies = try await HaoAPI.fetchWallpaperCommentReplies(rootId: id)
            expandedReplies[id] = replies
        } catch {
            actionError = "回复加载失败，请稍后重试"
        }
    }

    // MARK: - 加载

    private func sortChip(title: String, value: String) -> some View {
        Button {
            guard sort != value else { return }
            sort = value
            Task { await load() }
        } label: {
            Text(title)
                .font(.caption)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(sort == value ? Color.accentColor.opacity(0.2) : Color.gray.opacity(0.15))
                .cornerRadius(12)
        }
        .buttonStyle(.plain)
    }

    private func load() async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        loadMoreError = nil
        defer { isLoading = false }
        do {
            let result = try await HaoAPI.fetchWallpaperComments(
                wtId: wtId, sort: sort, size: 10, cursor: nil
            )
            comments = result.items
            total = result.total
            nextCursor = result.nextCursor
            uploaderId = result.uploaderId
            // 服务端给的已点赞态（有就同步到本地）。
            for comment in result.items {
                if let id = comment.id, comment.isLike == true {
                    likedCommentIds.insert(id)
                }
            }
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? "评论加载失败，请稍后重试"
        }
    }

    private func loadMore() async {
        guard let cursor = nextCursor, !isLoadingMore else { return }
        isLoadingMore = true
        loadMoreError = nil
        defer { isLoadingMore = false }
        do {
            let result = try await HaoAPI.fetchWallpaperComments(
                wtId: wtId, sort: sort, size: 10, cursor: cursor
            )
            comments.append(contentsOf: result.items)
            total = result.total
            nextCursor = result.nextCursor
        } catch {
            loadMoreError = "加载更多失败，请稍后重试"
        }
    }
}

/// 一条评论：头像、用户名、时间、内容、点赞数；置顶带小标；
/// 回复在下方缩进显示（头像 + 用户名 + 内容）；点赞 / 回复 / 置顶 / 删除 / 举报按钮。
private struct CommentRowView: View {
    let comment: WallpaperComment
    let isUploader: Bool
    let isMine: Bool
    let liked: Bool
    let likeDelta: Int
    let expandedReplies: [WallpaperReply]
    let isLoadingReplies: Bool
    let onLike: () -> Void
    let onReply: () -> Void
    let onPin: () -> Void
    let onDelete: () -> Void
    let onReport: () -> Void
    let onExpandReplies: () -> Void

    private var allReplies: [WallpaperReply] {
        comment.replies + expandedReplies
    }

    private var foldedRemaining: Int {
        let folded = comment.foldedCount ?? comment.foldedReplyCount ?? 0
        return max(0, folded - expandedReplies.count)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            AvatarImage(fileId: comment.userImg, size: 36)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(comment.userName.flatMap { $0.isEmpty ? nil : $0 } ?? "匿名用户")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .lineLimit(1)
                    if comment.pinned == true {
                        Text("置顶")
                            .font(.caption2)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.2))
                            .cornerRadius(8)
                    }
                    Spacer()
                    Text(comment.createTime ?? "")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }

                Text(comment.content ?? "")
                    .font(.subheadline)

                HStack(spacing: 16) {
                    Button(action: onLike) {
                        HStack(spacing: 4) {
                            Image(systemName: liked ? "hand.thumbsup.fill" : "hand.thumbsup")
                            Text("\((comment.likeCount ?? 0) + likeDelta)")
                        }
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(liked ? .accentColor : .secondary)
                    Button(action: onReply) {
                        HStack(spacing: 4) {
                            Image(systemName: "text.bubble")
                            Text("回复")
                        }
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(.secondary)
                    if isUploader {
                        Button(action: onPin) {
                            Text(comment.pinned == true ? "取消置顶" : "置顶")
                        }
                        .buttonStyle(.plain)
                        .foregroundColor(.secondary)
                    }
                    if isMine {
                        Button(action: onDelete) {
                            Text("删除")
                        }
                        .buttonStyle(.plain)
                        .foregroundColor(.red)
                    }
                    Button(action: onReport) {
                        Text("举报")
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(.secondary)
                }
                .font(.caption)

                if !allReplies.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(allReplies, id: \.id) { reply in
                            HStack(alignment: .top, spacing: 8) {
                                AvatarImage(fileId: reply.userImg, size: 24)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(reply.userName.flatMap { $0.isEmpty ? nil : $0 } ?? "匿名用户")
                                        .font(.caption)
                                        .fontWeight(.semibold)
                                        .lineLimit(1)
                                    Text(reply.content ?? "")
                                        .font(.caption)
                                }
                            }
                        }
                    }
                    .padding(8)
                    .background(Color.gray.opacity(0.08))
                    .cornerRadius(8)
                }

                if foldedRemaining > 0 {
                    Button(action: onExpandReplies) {
                        HStack {
                            if isLoadingReplies { ProgressView() }
                            Text("展开更多回复（\(foldedRemaining) 条）")
                        }
                    }
                    .font(.caption)
                    .buttonStyle(.plain)
                    .foregroundColor(.secondary)
                    .disabled(isLoadingReplies)
                }
            }
        }
    }
}
