import SwiftUI

/// 帖子详情的导航目标：ptCodeId 是帖子的 codeId。
struct ForumPostTarget: Hashable {
    let codeId: String
}

/// 板块页的导航目标：slug 是板块的 slug。
struct ForumBoardTarget: Hashable {
    let slug: String
}

/// 远程图片（社区 / 帖子 / 我的页共用）：
/// URL 为空时显示占位图标；加载中显示进度圈；加载失败显示占位图标。
/// 调用方在外面套 .frame / .clipShape / .cornerRadius 定尺寸和形状。
struct RemoteImageView: View {
    let url: URL?

    var body: some View {
        if let url {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image
                        .resizable()
                        .scaledToFill()
                case .empty:
                    ZStack {
                        Color.gray.opacity(0.2)
                        ProgressView()
                    }
                case .failure:
                    ZStack {
                        Color.gray.opacity(0.2)
                        Image(systemName: "photo")
                            .foregroundColor(.gray)
                    }
                @unknown default:
                    Color.gray.opacity(0.2)
                }
            }
        } else {
            ZStack {
                Color.gray.opacity(0.2)
                Image(systemName: "photo")
                    .foregroundColor(.gray)
            }
        }
    }
}

/// 头像 / 帖子图的裁剪图直链：fileId 为空时返回 nil。
func croppingURL(_ fileId: String?) -> URL? {
    guard let fileId, !fileId.isEmpty else { return nil }
    return HaoAPI.croppingImageURL(fileId: fileId)
}

/// 板块封面：coverTiers 第一档的 path 拼 CDN（HaoAPI.cdnBase + path）。
/// 没有可用档位时返回 nil。
func coverTierURL(_ tiers: [CoverTier]) -> URL? {
    guard let path = tiers.first?.path, !path.isEmpty else { return nil }
    return URL(string: HaoAPI.cdnBase + path)
}

/// 社区首页：热门帖子、作者榜、热搜标题、板块入口。
/// 只做「看」，不发帖、不回帖。
/// 带自己的 NavigationStack；帖子详情和板块页用 ForumPostTarget /
/// ForumBoardTarget 做值导航。
struct ForumView: View {
    @State private var home: ForumHome? = nil
    @State private var isLoading = false
    @State private var errorMessage: String? = nil

    /// 热门帖子组：postBoards 里 key 为 recentHot 的那组。
    private var hotPostGroup: ForumBoardGroup? {
        home?.postBoards.first { $0.key == "recentHot" }
    }

    /// 作者榜组：authorBoards 里 key 为 recentPopular 的那组。
    private var authorGroup: ForumBoardGroup? {
        home?.authorBoards.first { $0.key == "recentPopular" }
    }

    var body: some View {
        NavigationStack {
            Group {
                if isLoading, home == nil {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let errorMessage, home == nil {
                    errorView(message: errorMessage)
                } else if let home {
                    contentView(home: home)
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .navigationTitle("社区")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: ForumPostTarget.self) { target in
                PostDetailView(codeId: target.codeId)
            }
            .navigationDestination(for: ForumBoardTarget.self) { target in
                BoardView(slug: target.slug)
            }
            .task {
                await load()
            }
        }
    }

    // MARK: - 内容

    private func contentView(home: ForumHome) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if let group = hotPostGroup, !group.items.isEmpty {
                    hotPostsSection(group: group)
                }
                if let group = authorGroup, !group.items.isEmpty {
                    authorSection(group: group)
                }
                if !home.posts.isEmpty {
                    hotTitlesSection(titles: home.posts)
                }
                boardsEntrySection
                if hotPostGroup == nil, authorGroup == nil, home.posts.isEmpty {
                    Text("暂无社区内容")
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.top, 40)
                }
            }
            .padding()
        }
        // iOS 26 悬浮 tab 栏会盖住底部内容，留出 88pt。
        .safeAreaInset(edge: .bottom) {
            Color.clear.frame(height: 88)
        }
    }

    /// ① 热门帖子：封面图、标题、点赞 / 收藏 / 浏览数，点按进帖子详情。
    private func hotPostsSection(group: ForumBoardGroup) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(group.name ?? "热门帖子")
                .font(.headline)
            ForEach(Array(group.items.enumerated()), id: \.offset) { _, item in
                hotPostRow(item: item)
            }
        }
    }

    @ViewBuilder
    private func hotPostRow(item: ForumBoardItem) -> some View {
        let row = HStack(spacing: 12) {
            RemoteImageView(url: croppingURL(item.cover))
                .frame(width: 64, height: 64)
                .cornerRadius(8)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title ?? "无标题")
                    .font(.subheadline)
                    .lineLimit(2)
                HStack(spacing: 12) {
                    if let likes = item.likes {
                        Text("点赞 \(likes)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    if let favorites = item.favorites {
                        Text("收藏 \(favorites)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    if let main = item.main {
                        Text("\(groupMainLabel ?? "浏览") \(main)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }
            Spacer()
        }
        .contentShape(Rectangle())
        if let codeId = item.id, !codeId.isEmpty {
            NavigationLink(value: ForumPostTarget(codeId: codeId)) {
                row
            }
            .buttonStyle(.plain)
        } else {
            row
        }
    }

    /// 热门帖子组的主指标标签（实测是「热度」）；没有就用「浏览」。
    private var groupMainLabel: String? {
        hotPostGroup?.mainLabel
    }

    /// ② 作者榜：横向滚动，头像、名字、粉丝数，纯展示不跳转。
    private func authorSection(group: ForumBoardGroup) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(group.name ?? "作者榜")
                .font(.headline)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 16) {
                    ForEach(Array(group.items.enumerated()), id: \.offset) { _, item in
                        VStack(spacing: 6) {
                            RemoteImageView(url: croppingURL(item.img))
                                .frame(width: 56, height: 56)
                                .clipShape(Circle())
                            Text(item.title ?? "匿名")
                                .font(.caption)
                                .lineLimit(1)
                                .frame(width: 76)
                            if let fans = item.fans {
                                Text("粉丝 \(fans)")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    /// ③ 热搜标题：posts 的 postsTitle 列表，点按进帖子详情。
    private func hotTitlesSection(titles: [ForumHotTitle]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("热搜标题")
                .font(.headline)
            ForEach(Array(titles.enumerated()), id: \.offset) { index, item in
                let row = HStack(spacing: 8) {
                    Text("\(index + 1)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .frame(width: 20, alignment: .leading)
                    Text(item.postsTitle ?? "无标题")
                        .font(.subheadline)
                        .lineLimit(1)
                    Spacer()
                }
                .contentShape(Rectangle())
                if let codeId = item.ptCodeId, !codeId.isEmpty {
                    NavigationLink(value: ForumPostTarget(codeId: codeId)) {
                        row
                    }
                    .buttonStyle(.plain)
                } else {
                    row
                }
            }
        }
    }

    /// ④ 板块入口：进板块列表页。
    private var boardsEntrySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("板块")
                .font(.headline)
            NavigationLink {
                BoardListView()
            } label: {
                HStack {
                    Text("浏览全部板块")
                        .font(.subheadline)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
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
            home = try await HaoAPI.fetchForumHome()
        } catch let error as APIError {
            errorMessage = error.errorDescription
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
