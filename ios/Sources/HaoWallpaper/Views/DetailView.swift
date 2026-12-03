import AVKit
import Combine
import SwiftUI

/// 详情页（v2.0 原生重做）：顶部大图（静态 previewPath，动态 VideoPlayer
/// 循环播 videoPath，视频加载失败退回缩略图）；下面是可点标签、作者区、
/// 信息、保存 / 下载原图 / 本地收藏 / 服务端收藏 / 分享、评论区。
/// 没有 NavigationStack，靠祖先的栈；没有原站网页入口。
struct DetailView: View {
    let item: WallpaperItem

    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var favorites: FavoritesStore
    @EnvironmentObject private var authStore: AuthStore
    @EnvironmentObject private var history: HistoryStore

    @State private var showLogin = false
    @State private var loginPurpose: LoginPurpose = .none
    @State private var searchLabel: String? = nil
    @State private var alertText: String? = nil
    @State private var isSaving = false
    @State private var isDownloadingOriginal = false
    @State private var videoFailed = false
    @State private var player: AVPlayer? = nil
    @State private var cancellables = Set<AnyCancellable>()

    // 服务端状态（登录后进页面加载）。
    @State private var remainingDownloads: Int? = nil
    @State private var serverFavorited = false
    @State private var isTogglingFavorite = false
    @State private var favorDelta = 0
    @State private var isFollowing: Bool? = nil
    @State private var isTogglingFollow = false
    @State private var serverStateLoading = false

    // 详情真数据（G12/G13/G14）：getWallpaperDetails 一次返回的作者、相似推荐、标签、所属板块。
    @State private var details: WallpaperDetailsResponse? = nil
    @State private var boards: [ForumBoard] = []
    @State private var detailsLoaded = false

    // 下载次数用完（G17）。人机验证（G16）v2.1.15 已改成后台静默自动完成，
    // 不再弹验证页：3004 时自动算题验证后重试下载。
    @State private var showTaskCenter = false
    @State private var showExhaustedAlert = false
    @State private var exhaustedMessage = ""
    @State private var showVideoDownloadConfirm = false

    /// 登录页弹出后的目的：只有「下载原图」在登录成功后继续下载；
    /// 服务端收藏 / 关注登录成功后不自动执行，只留在详情页。
    private enum LoginPurpose {
        case none
        case downloadOriginal
    }

    private var isFavorite: Bool { favorites.contains(item) }

    private var categoryText: String {
        if let name = appState.categoryName(for: item.typeId) {
            return name
        }
        if let typeId = item.typeId {
            return "分类 " + String(typeId.prefix(8))
        }
        return "未知分类"
    }

    /// 收藏量：列表项自带的服务端数字 + 本次服务端收藏成功后的本地增减。
    private var favorCountText: String {
        let base = Int(item.favorCount ?? "") ?? 0
        return String(base + favorDelta)
    }

    /// 作者名：详情接口给的真实作者名；拿不到时用列表项的 userId 兜底。
    private var authorDisplayName: String? {
        if let name = details?.wallpaperRestData?.userName, !name.isEmpty {
            return name
        }
        guard let userId = item.userId, !userId.isEmpty else { return nil }
        return "作者" + String(userId.prefix(8))
    }

    /// 作者 id：详情接口的 uid 优先（关注、进主页都用它），拿不到用列表项的 userId。
    private var authorUid: String? {
        if let uid = details?.wallpaperRestData?.uid, !uid.isEmpty {
            return uid
        }
        return item.userId
    }

    /// 详情页要显示的标签：详情接口的 facets / labelList 优先，拿不到用列表项的。
    private var displayLabels: [String] {
        if let facets = details?.wallpaperRestData?.facets, !facets.isEmpty {
            return facets
        }
        if let labels = details?.esWallpaperDetails?.labelList, !labels.isEmpty {
            return labels
        }
        return item.labelList
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                previewSection

                VStack(alignment: .leading, spacing: 12) {
                    // 标签 chips：点任一标签弹出 SearchView 搜该标签。
                    if !displayLabels.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(displayLabels, id: \.self) { label in
                                    Button {
                                        searchLabel = label
                                    } label: {
                                        Text(label)
                                            .font(.caption)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5)
                                            .background(Color.gray.opacity(0.15))
                                            .cornerRadius(12)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    infoGrid

                    authorSection

                    // 所属板块：点按进板块页。
                    if !boards.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("所属板块")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(Array(boards.enumerated()), id: \.offset) { _, board in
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
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // 打赏（G15）：作者开了打赏才显示；只做静态展示，
                    // 文案按站方来，扫码用微信赞赏码（作者在打赏设置里传的图，
                    // 详情接口不返回二维码，这里不编一个假的）。
                    if details?.wallpaperRestData?.rewardEnabled == true {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("打赏作者")
                                .font(.subheadline)
                            Text("喜欢这张壁纸？打开微信扫一扫作者的赞赏码，支持一下作者。")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }

                    // 设备预览（G28）：手机 / 电脑两种比例看同一张图，纯展示。
                    devicePreviewSection

                    // 保存预览图 + 下载原图
                    VStack(alignment: .leading, spacing: 6) {
                        Button {
                            Task { await save() }
                        } label: {
                            HStack {
                                if isSaving { ProgressView() }
                                Image(systemName: "square.and.arrow.down")
                                Text(item.isVideo ? "保存视频到相册" : "保存到相册")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(isSaving)
                        Text("保存预览图（约 2K）。原图链接 5 分钟有效、仅能使用一次；视频原图为 mp4。")
                            .font(.caption)
                            .foregroundColor(.secondary)

                        Button {
                            if item.isVideo {
                                // G28：视频原图下载前先弹窗说明格式与时效。
                                showVideoDownloadConfirm = true
                            } else {
                                Task { await downloadOriginal() }
                            }
                        } label: {
                            HStack {
                                if isDownloadingOriginal { ProgressView() }
                                Image(systemName: "arrow.down.doc")
                                Text(authStore.isLoggedIn ? "下载原图" : "下载原图（需登录）")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .disabled(isDownloadingOriginal)
                        if let remaining = remainingDownloads {
                            Text("今日剩余 \(remaining) 次")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        if !authStore.isLoggedIn {
                            Text("原站只支持微信扫码登录：点此按钮弹出二维码，微信扫一扫，登录成功后直接下载原图，不用跳转、不用复制链接。")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }

                    // 本地收藏 和 服务端收藏是两个独立按钮，不要混在一起。
                    HStack(spacing: 12) {
                        Button {
                            favorites.toggle(item)
                        } label: {
                            Label(isFavorite ? "已本地收藏" : "本地收藏",
                                  systemImage: isFavorite ? "heart.fill" : "heart")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .foregroundColor(isFavorite ? .red : .primary)

                        Button {
                            Task { await toggleServerFavorite() }
                        } label: {
                            HStack {
                                if isTogglingFavorite { ProgressView() }
                                Image(systemName: serverFavorited ? "heart.fill" : "heart")
                                Text(serverFavorited ? "已收藏" : "收藏")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .foregroundColor(serverFavorited ? .red : .primary)
                        .disabled(isTogglingFavorite)

                        if let shareURL = item.previewURL ?? item.thumbURL {
                            ShareLink(item: shareURL) {
                                Label("分享", systemImage: "square.and.arrow.up")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                        }
                    }

                    Divider()

                    // 相似推荐（G12）：详情接口给的 28 条，横向滚动，点按进详情页。
                    if let recommendations = details?.wallpaperRecommendList, !recommendations.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("相似推荐")
                                .font(.headline)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 12) {
                                    ForEach(recommendations) { recommendation in
                                        NavigationLink(value: recommendation) {
                                            WallpaperCardView(item: recommendation, kind: .tall)
                                                .frame(width: 120)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }

                    CommentsView(wtId: item.wtId)
                }
                .padding(.horizontal)
            }
            .padding(.bottom)
        }
        // iOS 26 悬浮 tab 栏会盖住底部内容，留出 88pt。
        .safeAreaInset(edge: .bottom) {
            Color.clear.frame(height: 88)
        }
        .navigationTitle(item.title)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(for: WallpaperItem.self) { recommended in
            DetailView(item: recommended)
        }
        .navigationDestination(for: ForumBoardTarget.self) { target in
            BoardView(slug: target.slug)
        }
        .navigationDestination(for: UserProfileTarget.self) { target in
            UserProfileView(uid: target.uid, name: target.name)
        }
        .task {
            // 进详情页就记一条浏览记录（去重、最新在前，最多 100 条）。
            history.record(item)
            await loadDetails()
            await loadServerState()
        }
        .onChange(of: authStore.isLoggedIn) { loggedIn in
            if loggedIn {
                Task { await loadServerState() }
            } else {
                // 退出登录：服务端态全部清掉，未登录不再显示。
                remainingDownloads = nil
                serverFavorited = false
                favorDelta = 0
                isFollowing = nil
            }
        }
        .sheet(isPresented: Binding(
            get: { searchLabel != nil },
            set: { if !$0 { searchLabel = nil } }
        )) {
            SearchView(initialKeyword: searchLabel ?? "")
        }
        .sheet(isPresented: $showLogin) {
            WeChatLoginView {
                // 只有下载原图在登录成功后继续下载；收藏 / 关注不自动执行。
                if loginPurpose == .downloadOriginal {
                    Task { await downloadOriginal() }
                }
                loginPurpose = .none
            }
        }
        .sheet(isPresented: $showTaskCenter) {
            NavigationStack {
                TaskCenterView()
            }
        }
        .alert(
            "下载次数用完了",
            isPresented: $showExhaustedAlert
        ) {
            Button("去任务中心") {
                showTaskCenter = true
            }
            Button("知道了", role: .cancel) {}
        } message: {
            Text(exhaustedMessage)
        }
        .alert(
            "下载视频原图",
            isPresented: $showVideoDownloadConfirm
        ) {
            Button("下载") {
                Task { await downloadOriginal() }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("视频原图为 mp4 格式，链接 5 分钟有效、仅能使用一次，下载后保存到相册。")
        }
        .alert("提示",
               isPresented: Binding(get: { alertText != nil }, set: { if !$0 { alertText = nil } }),
               presenting: alertText) { _ in
            Button("好", role: .cancel) {}
        } message: { text in
            Text(text)
        }
    }

    // MARK: - 预览区

    @ViewBuilder
    private var previewSection: some View {
        if item.isVideo, let videoURL = item.videoURL, !videoFailed {
            VideoPlayer(player: player)
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .onAppear {
                    setupPlayer(url: videoURL)
                }
                .onDisappear {
                    player?.pause()
                }
        } else {
            AsyncImage(url: item.previewURL ?? item.thumbURL) { phase in
                switch phase {
                case .empty:
                    ZStack {
                        Color.gray.opacity(0.2)
                        ProgressView()
                    }
                    .aspectRatio(item.aspectRatio ?? (16.0 / 9.0), contentMode: .fit)
                case .success(let image):
                    image
                        .resizable()
                        .scaledToFit()
                case .failure:
                    ZStack {
                        Color.gray.opacity(0.2)
                        VStack(spacing: 8) {
                            Image(systemName: "photo")
                            Text("预览图加载失败")
                                .font(.caption)
                        }
                        .foregroundColor(.gray)
                    }
                    .aspectRatio(16.0 / 9.0, contentMode: .fit)
                @unknown default:
                    Color.gray.opacity(0.2)
                }
            }
        }
    }

    // MARK: - 信息

    private var infoGrid: some View {
        VStack(alignment: .leading, spacing: 8) {
            infoRow(label: "分类", value: categoryText)
            if !item.resolutionText.isEmpty {
                infoRow(label: "分辨率", value: item.resolutionText)
            }
            if let fileMb = item.fileMb {
                infoRow(label: "大小", value: fileMb)
            }
            infoRow(label: "下载量", value: item.downCount ?? "0")
            infoRow(label: "收藏量", value: favorCountText)
            if let createTime = item.createTime {
                infoRow(label: "发布时间", value: createTime)
            }
        }
        .font(.subheadline)
    }

    private func infoRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .foregroundColor(.secondary)
                .frame(width: 64, alignment: .leading)
            Text(value)
        }
    }

    // MARK: - 作者区

    @ViewBuilder
    private var authorSection: some View {
        if let authorName = authorDisplayName {
            HStack(spacing: 12) {
                AvatarImage(fileId: details?.wallpaperRestData?.userImg, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    // 作者名可点进他人主页。
                    if let uid = authorUid, !uid.isEmpty {
                        NavigationLink(value: UserProfileTarget(uid: uid, name: authorName)) {
                            Text(authorName)
                                .font(.subheadline)
                        }
                        .buttonStyle(.plain)
                    } else {
                        Text(authorName)
                            .font(.subheadline)
                    }
                    if let brief = details?.wallpaperRestData?.userBrief, !brief.isEmpty {
                        Text(brief)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(2)
                    } else if let fans = details?.wallpaperRestData?.fansCount {
                        Text("粉丝 \(fans)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                Spacer()
                // 关注态查不到（未登录 / userId 为空 / 接口无此人）时不显示按钮。
                if let following = isFollowing {
                    Button {
                        Task { await toggleFollow() }
                    } label: {
                        Text(following ? "已关注" : "关注")
                    }
                    .buttonStyle(.bordered)
                    .disabled(isTogglingFollow)
                }
            }
        }
    }

    // MARK: - 设备预览（G28）

    /// 手机 / 电脑两种比例看同一张图，纯展示。
    private var devicePreviewSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("设备预览")
                .font(.caption)
                .foregroundColor(.secondary)
            HStack(spacing: 12) {
                VStack(spacing: 4) {
                    RemoteImageView(url: item.previewURL ?? item.thumbURL)
                        .frame(width: 72, height: 128)
                        .cornerRadius(8)
                    Text("手机")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                VStack(spacing: 4) {
                    RemoteImageView(url: item.previewURL ?? item.thumbURL)
                        .frame(width: 160, height: 90)
                        .cornerRadius(8)
                    Text("电脑")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                Spacer()
            }
        }
    }

    // MARK: - 服务端状态

    /// 详情真数据：getWallpaperDetails + 所属板块；失败不报错，页面照常用列表项数据。
    private func loadDetails() async {
        guard !detailsLoaded else { return }
        detailsLoaded = true
        let kind = item.isWide ? 1 : 2
        if let fetched = try? await HaoAPI.fetchWallpaperDetails(wtId: item.wtId, kind: kind) {
            details = fetched
        }
        if let fetchedBoards = try? await HaoAPI.fetchWallpaperBoards(wtId: item.wtId) {
            boards = fetchedBoards
        }
    }

    /// 登录时进页面加载：剩余下载次数、服务端收藏态、作者关注态。
    /// 匿名或任一接口失败时只不显示对应 UI，不报错、不编数据。
    private func loadServerState() async {
        guard authStore.isLoggedIn, !serverStateLoading else { return }
        serverStateLoading = true
        defer { serverStateLoading = false }
        if let count = try? await HaoAPI.fetchDownCount(
            soType: item.isVideo ? 3 : 1, wtId: item.wtId
        ) {
            remainingDownloads = count
        }
        if let states = try? await HaoAPI.fetchViewerWallpaperStates(ids: [item.wtId]) {
            serverFavorited = states[item.wtId] ?? false
        }
        if let userId = authorUid, !userId.isEmpty,
           let states = try? await HaoAPI.fetchViewerUserStates(ids: [userId]),
           let state = states[userId],
           let followed = state.followed,
           state.isSelf != true {
            isFollowing = followed
        }
    }

    private func toggleServerFavorite() async {
        guard authStore.isLoggedIn else {
            loginPurpose = .none
            showLogin = true
            return
        }
        guard !isTogglingFavorite else { return }
        isTogglingFavorite = true
        defer { isTogglingFavorite = false }
        do {
            let result = try await HaoAPI.toggleWallpaperFavorite(
                wtId: item.wtId, active: !serverFavorited
            )
            if result.changed {
                favorDelta += result.active ? 1 : -1
            }
            serverFavorited = result.active
        } catch let error as APIError {
            if case .notLoggedIn = error {
                authStore.logout()
                alertText = "登录已过期，请重新登录"
                loginPurpose = .none
                showLogin = true
            } else {
                alertText = error.errorDescription
            }
        } catch {
            alertText = "收藏失败：\(error.localizedDescription)"
        }
    }

    private func toggleFollow() async {
        guard let userId = authorUid, !userId.isEmpty else { return }
        guard authStore.isLoggedIn else {
            loginPurpose = .none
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
                alertText = "登录已过期，请重新登录"
                loginPurpose = .none
                showLogin = true
            } else {
                alertText = error.errorDescription
            }
        } catch {
            alertText = "关注失败：\(error.localizedDescription)"
        }
    }

    // MARK: - 视频播放

    private func setupPlayer(url: URL) {
        guard player == nil else { return }
        let newPlayer = AVPlayer(url: url)
        // 视频加载失败 -> 退回缩略图。
        if let currentItem = newPlayer.currentItem {
            currentItem.publisher(for: \.status)
                .sink { status in
                    if status == .failed {
                        videoFailed = true
                    }
                }
                .store(in: &cancellables)
            // 循环播放。
            NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime, object: currentItem)
                .sink { _ in
                    newPlayer.seek(to: .zero)
                    newPlayer.play()
                }
                .store(in: &cancellables)
        }
        player = newPlayer
        newPlayer.play()
    }

    // MARK: - 保存

    /// 下载原图：未登录时弹出 App 内微信二维码，扫码登录成功后直接接着下载；
    /// 登录后调 getCompleteUrl 拿站方给的原图直链（dw1.haowallpaper.com 的
    /// 一次性签名链接，5 分钟过期），拿到就直接下载保存到相册，
    /// 不用复制链接、不用跳浏览器、不用 Edge。
    private func downloadOriginal() async {
        guard authStore.isLoggedIn else {
            loginPurpose = .downloadOriginal
            showLogin = true
            return
        }
        isDownloadingOriginal = true
        defer { isDownloadingOriginal = false }
        // 429/400 限流在 fetchOriginalURL 里已经退避重试过。
        // v2.1.15：站方 3004 时不再弹人机验证页，后台静默自动验证一次
        // 通过后直接重试下载，用户只点一下「下载原图」。
        var autoVerified = false
        while true {
            do {
                switch try await HaoAPI.fetchOriginalURL(wtId: item.wtId) {
                case .url(let url):
                    if item.isVideo {
                        try await PhotoSaver.saveVideo(from: url)
                    } else {
                        try await PhotoSaver.saveImage(from: url)
                    }
                    if let remaining = remainingDownloads {
                        remainingDownloads = max(0, remaining - 1)
                    }
                    alertText = "原图已保存到相册"
                    return
                case .queued:
                    alertText = "原图正在准备中，稍后再试一次"
                    return
                }
            } catch let error as APIError {
                if case .notLoggedIn = error {
                    // 登录过期只清本地登录态并提示重新登录。
                    authStore.logout()
                    alertText = "登录已过期，请在「我的」页重新登录"
                    return
                } else if case .needsHumanCheck = error {
                    // G16：站方 3004，后台静默自动验证，通过就重试，
                    // 只自动验证一次，失败不再弹验证页。
                    if autoVerified {
                        alertText = "下载失败，请稍后再试一次"
                        return
                    }
                    autoVerified = true
                    if await HaoAPI.autoVerifyHumanCheck() {
                        continue
                    }
                    alertText = "下载失败，请稍后再试一次"
                    return
                } else if let message = error.errorDescription,
                          isDownloadExhausted(message) {
                    // G17：下载次数用完，按站方原话弹窗，给去任务中心的入口。
                    exhaustedMessage = message + "\n做任务可以领下载次数。"
                    showExhaustedAlert = true
                    return
                } else {
                    alertText = error.errorDescription
                    return
                }
            } catch {
                alertText = "原图下载失败：\(error.localizedDescription)"
                return
            }
        }
    }

    /// 下载次数用完的站方文案：含「次数」「额度」「用完」「不足」「上限」「已达」等词。
    private func isDownloadExhausted(_ message: String) -> Bool {
        ["次数", "额度", "用完", "不足", "上限", "已达", "耗尽", "不够"].contains { message.contains($0) }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        do {
            if item.isVideo, let url = item.videoURL {
                try await PhotoSaver.saveVideo(from: url)
            } else if let url = item.previewURL ?? item.thumbURL {
                try await PhotoSaver.saveImage(from: url)
            } else {
                throw SaveError.noURL
            }
            alertText = "已保存到相册"
        } catch {
            alertText = (error as? LocalizedError)?.errorDescription ?? "保存失败：\(error.localizedDescription)"
        }
    }
}
