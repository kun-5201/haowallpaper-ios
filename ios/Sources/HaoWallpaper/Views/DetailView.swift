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

    @State private var showSite = false
    @State private var alertText: String? = nil
    @State private var isSaving = false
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
        .navigationTitle(item.title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showSite) {
            WebViewSheet(url: item.detailURL, title: "原站详情")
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
