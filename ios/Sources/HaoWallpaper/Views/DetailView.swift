import AVKit
import Combine
import SwiftUI

/// 详情页：顶部大图（静态 previewPath，动态 VideoPlayer 播 videoPath，
/// 视频加载失败退回缩略图）；下面是标签、分辨率、大小、下载量、收藏量、
/// 发布时间、分类名；按钮：保存到相册 / 分享 / 在原站打开 / 收藏。
struct DetailView: View {
    let item: WallpaperItem

    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var favorites: FavoritesStore
    @EnvironmentObject private var authStore: AuthStore

    @State private var showSite = false
    @State private var showLogin = false
    @State private var alertText: String? = nil
    @State private var isSaving = false
    @State private var isDownloadingOriginal = false
    @State private var videoFailed = false
    @State private var player: AVPlayer? = nil
    @State private var cancellables = Set<AnyCancellable>()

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

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                previewSection

                VStack(alignment: .leading, spacing: 12) {
                    // 标签 chips
                    if !item.labelList.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(item.labelList, id: \.self) { label in
                                    Text(label)
                                        .font(.caption)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(Color.gray.opacity(0.15))
                                        .cornerRadius(12)
                                }
                            }
                        }
                    }

                    infoGrid

                    // 保存按钮 + 说明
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
                        Text("保存预览图（约 2K）。原图 4K 需在原站登录后下载。")
                            .font(.caption)
                            .foregroundColor(.secondary)

                        Button {
                            Task { await downloadOriginal() }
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
                        if !authStore.isLoggedIn {
                            Text("原站只支持微信扫码登录：点此按钮弹出二维码，微信扫一扫，登录成功后直接下载原图，不用跳转、不用复制链接。")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }

                    HStack(spacing: 12) {
                        Button {
                            favorites.toggle(item)
                        } label: {
                            Label(isFavorite ? "已收藏" : "收藏",
                                  systemImage: isFavorite ? "heart.fill" : "heart")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .foregroundColor(isFavorite ? .red : .primary)

                        if let shareURL = item.previewURL ?? item.thumbURL {
                            ShareLink(item: shareURL) {
                                Label("分享", systemImage: "square.and.arrow.up")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                        }

                        Button {
                            showSite = true
                        } label: {
                            Label("在原站打开", systemImage: "safari")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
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
        .sheet(isPresented: $showSite) {
            WebViewSheet(
                url: item.detailURL,
                title: "原站详情",
                onUserDataCookie: { value in
                    _ = authStore.applyUserDataCookie(value)
                }
            )
        }
        .sheet(isPresented: $showLogin) {
            WeChatLoginView {
                // 登录成功：直接接着下载原图，不用再点一次、不用跳转。
                Task { await downloadOriginal() }
            }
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
            infoRow(label: "收藏量", value: item.favorCount ?? "0")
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
            showLogin = true
            return
        }
        isDownloadingOriginal = true
        defer { isDownloadingOriginal = false }
        // 429/400 限流在 fetchOriginalURL 里已经退避重试过，这里只调一次。
        do {
            switch try await HaoAPI.fetchOriginalURL(wtId: item.wtId) {
            case .url(let url):
                if item.isVideo {
                    try await PhotoSaver.saveVideo(from: url)
                } else {
                    try await PhotoSaver.saveImage(from: url)
                }
                alertText = "原图已保存到相册"
            case .queued:
                alertText = "原图正在准备中，稍后再试一次"
            }
        } catch let error as APIError {
            if case .notLoggedIn = error {
                WebView.clearLoginCookies()
                authStore.logout()
                alertText = "登录已过期，请在「我的」页重新登录"
            } else {
                alertText = error.errorDescription
            }
        } catch {
            alertText = "原图下载失败：\(error.localizedDescription)"
        }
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
