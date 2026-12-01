import SwiftUI

/// 壁纸评论区（共用组件）：标题「评论（总数）」+ 热门 / 最新两档切换；
/// 每条显示头像、用户名、时间、内容、点赞数，置顶的带「置顶」小标，
/// 有回复的在下方缩进显示；加载更多用 nextCursor。
/// 不做发评论框（v2.1 的事）。
struct CommentsView: View {
    let wtId: String

    @State private var sort = "hot"
    @State private var comments: [WallpaperComment] = []
    @State private var total: Int? = nil
    @State private var nextCursor: String? = nil
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var errorMessage: String? = nil
    @State private var loadMoreError: String? = nil
    @State private var didLoad = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(total.map { "评论（\($0)）" } ?? "评论")
                    .font(.headline)
                Spacer()
                sortChip(title: "热门", value: "hot")
                sortChip(title: "最新", value: "new")
            }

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
                    CommentRowView(comment: comment)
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
        }
        .task {
            if !didLoad {
                didLoad = true
                await load()
            }
        }
    }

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
/// 回复在下方缩进显示（头像 + 用户名 + 内容）。
private struct CommentRowView: View {
    let comment: WallpaperComment

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            avatarView(userImg: comment.userImg, size: 36)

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

                HStack(spacing: 4) {
                    Image(systemName: "hand.thumbsup")
                    Text("\(comment.likeCount ?? 0)")
                }
                .font(.caption)
                .foregroundColor(.secondary)

                if !comment.replies.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(comment.replies, id: \.id) { reply in
                            HStack(alignment: .top, spacing: 8) {
                                avatarView(userImg: reply.userImg, size: 24)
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
            }
        }
    }

    @ViewBuilder
    private func avatarView(userImg: String?, size: CGFloat) -> some View {
        if let url = avatarURL(for: userImg) {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image
                        .resizable()
                        .scaledToFill()
                default:
                    Image(systemName: "person.circle.fill")
                        .resizable()
                        .foregroundColor(.secondary)
                }
            }
            .frame(width: size, height: size)
            .clipShape(Circle())
        } else {
            Image(systemName: "person.circle.fill")
                .resizable()
                .frame(width: size, height: size)
                .foregroundColor(.secondary)
        }
    }

    private func avatarURL(for userImg: String?) -> URL? {
        guard let userImg, !userImg.isEmpty else { return nil }
        return HaoAPI.croppingImageURL(fileId: userImg)
    }
}
