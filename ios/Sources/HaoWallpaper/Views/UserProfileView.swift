import SwiftUI

/// 他人主页的导航目标：uid 是作者 id，name 仅做标题兜底。
struct UserProfileTarget: Hashable {
    let uid: String
    let name: String?
}

/// 他人主页（G10）：背景图 + 头像 + 名字 + 简介 + 地址 + 计数行（粉丝/关注/帖子/
/// 壁纸/获赞/浏览/下载/分享）+ 关注按钮；下面是「他的壁纸」（分页加载）、
/// 「他的帖子」（getUserPostsList 形状未实测，解不出来就隐藏该区）、
/// 粉丝 / 关注列表（点按进对方主页）。
/// 没有自己的 NavigationStack，靠祖先的栈；内部声明 WallpaperItem /
/// UserProfileTarget / ForumPostTarget 的目的地，放在哪个栈里都能跳。
struct UserProfileView: View {
    let uid: String
    let name: String?

    @EnvironmentObject private var authStore: AuthStore

    @State private var profile: UserProfileData? = nil
    @State private var isLoading = false
    @State private var errorMessage: String? = nil

    @State private var wallpapers: [WallpaperItem] = []
    @State private var wallpaperPage = 1
    @State private var wallpaperPages: Int? = nil
    @State private var isLoadingWallpapers = false
    @State private var wallpapersFailed = false

    @State private var posts: [ForumPostListItem] = []

    @State private var isFollowing: Bool? = nil
    @State private var isTogglingFollow = false
    @State private var showLogin = false
    @State private var alertMessage: String? = nil

    private var displayName: String {
        profile?.userName ?? name ?? "用户"
    }

    var body: some View {
        Group {
            if isLoading, profile == nil {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage, profile == nil {
                errorView(message: errorMessage)
            } else if let profile {
                contentView(profile: profile)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle(displayName)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(for: WallpaperItem.self) { item in
            DetailView(item: item)
        }
        .navigationDestination(for: UserProfileTarget.self) { target in
            UserProfileView(uid: target.uid, name: target.name)
        }
        .navigationDestination(for: ForumPostTarget.self) { target in
            PostDetailView(codeId: target.codeId)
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
        .task {
            await load()
        }
    }

    // MARK: - 内容

    private func contentView(profile: UserProfileData) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                headerView(profile: profile)

                countsView(profile: profile)

                if !wallpapers.isEmpty || isLoadingWallpapers {
                    wallpapersSection
                } else if wallpapersFailed {
                    Text("他的壁纸暂不可用")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }

                if !posts.isEmpty {
                    postsSection
                }

                if !profile.fansList.isEmpty {
                    peopleSection(title: "粉丝", people: profile.fansList)
                }
                if !profile.followList.isEmpty {
                    peopleSection(title: "关注", people: profile.followList)
                }
            }
            .padding()
        }
        // iOS 26 悬浮 tab 栏会盖住底部内容，留出 88pt。
        .safeAreaInset(edge: .bottom) {
            Color.clear.frame(height: 88)
        }
    }

    private func headerView(profile: UserProfileData) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let bgURL = profile.userBgURL {
                RemoteImageView(url: bgURL)
                    .frame(maxWidth: .infinity)
                    .aspectRatio(16.0 / 9.0, contentMode: .fill)
                    .clipped()
                    .cornerRadius(12)
            }
            HStack(spacing: 12) {
                AvatarImage(fileId: profile.userImg, size: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text(profile.userName ?? "用户")
                        .font(.headline)
                    if let brief = profile.userBrief, !brief.isEmpty {
                        Text(brief)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(2)
                    }
                    if let address = profile.address, !address.isEmpty {
                        Text(address)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                Spacer()
                if profile.isThis != true {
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
            if profile.rewardEnabled == true {
                Text("这位作者已开通打赏，详情页可以看到打赏入口。")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }

    private func countsView(profile: UserProfileData) -> some View {
        let counts = profile.repUserCount
        let items: [(String, Int?)] = [
            ("粉丝", counts?.fansCount),
            ("关注", counts?.followCount),
            ("帖子", counts?.postsCount),
            ("分享", counts?.shareCount),
            ("获赞", counts?.likeCount),
            ("浏览", counts?.lookCount),
            ("下载", counts?.downloadedCount),
        ]
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 20) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    if let value = item.1 {
                        VStack(spacing: 2) {
                            Text("\(value)")
                                .font(.subheadline)
                                .fontWeight(.semibold)
                            Text(item.0)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
        }
    }

    private var wallpapersSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("他的壁纸")
                .font(.headline)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(wallpapers) { item in
                    NavigationLink(value: item) {
                        WallpaperCardView(item: item, kind: .tall)
                    }
                    .buttonStyle(.plain)
                    .onAppear {
                        if item.id == wallpapers.last?.id {
                            Task { await loadMoreWallpapers() }
                        }
                    }
                }
            }
            if isLoadingWallpapers {
                HStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
            }
        }
    }

    private var postsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("他的帖子")
                .font(.headline)
            ForEach(posts) { post in
                let row = HStack(spacing: 10) {
                    if let fileId = post.coverFileId {
                        RemoteImageView(url: croppingURL(fileId))
                            .frame(width: 56, height: 56)
                            .cornerRadius(8)
                    }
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

    private func peopleSection(title: String, people: [ProfilePersonItem]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
            ForEach(Array(people.enumerated()), id: \.offset) { _, person in
                let row = HStack(spacing: 10) {
                    AvatarImage(fileId: person.userImg, size: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(person.userName ?? "用户")
                            .font(.subheadline)
                        if let brief = person.userBrief, !brief.isEmpty {
                            Text(brief)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
                if let personUid = person.uid, !personUid.isEmpty {
                    NavigationLink(value: UserProfileTarget(uid: personUid, name: person.userName)) {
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
            let fetched = try await HaoAPI.fetchUserProfileData(uid: uid)
            profile = fetched
            if let followed = fetched.isFollow, fetched.isThis != true {
                isFollowing = followed
            }
            await loadWallpapersPage(page: 1)
            await loadPosts()
        } catch let error as APIError {
            errorMessage = error.errorDescription
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadWallpapersPage(page: Int) async {
        guard !isLoadingWallpapers else { return }
        isLoadingWallpapers = true
        defer { isLoadingWallpapers = false }
        do {
            let result = try await HaoAPI.fetchUserWallpapers(page: page, uid: uid)
            if page == 1 {
                wallpapers = result.list
            } else {
                wallpapers.append(contentsOf: result.list)
            }
            wallpaperPage = page
            wallpaperPages = result.pages
        } catch {
            if page == 1 { wallpapersFailed = true }
        }
    }

    private func loadMoreWallpapers() async {
        if let pages = wallpaperPages, wallpaperPage >= pages { return }
        await loadWallpapersPage(page: wallpaperPage + 1)
    }

    /// 他的帖子：getUserPostsList 形状未实测，解不出来就隐藏该区，不编数据。
    private func loadPosts() async {
        guard let raw = try? await HaoAPI.fetchUserPostsList(uid: uid) else { return }
        posts = decodeRawArray(raw)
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
            let result = try await HaoAPI.toggleUserFollow(userId: uid, active: !(isFollowing ?? false))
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
