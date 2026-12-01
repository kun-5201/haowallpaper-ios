import SwiftUI
import UIKit

/// 头像裁剪的目标：头像 tab 点卡片后进裁剪页。
struct AvatarCropTarget: Hashable {
    let item: WallpaperItem
}

/// 头像 tab：顶部一句话，下面是头像列表，点卡片进裁剪页。
struct AvatarView: View {
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Text("选图 → 裁剪 → 保存头像")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .padding(.vertical, 8)
                WallpaperListView(query: WallpaperQuery(kind: .avatar), linkDestination: .avatarCrop)
            }
            .navigationDestination(for: AvatarCropTarget.self) { target in
                AvatarCropView(item: target.item)
            }
        }
    }
}

/// 原生头像裁剪器：拖动 + 双指缩放，方形裁剪框，三档圆形预览，
/// 导出 1024×1024 带「哲风壁纸」水印，保存到相册。
struct AvatarCropView: View {
    let item: WallpaperItem

    /// 裁剪框边长 = min(屏幕宽 - 32, 340)。
    private var cropSize: CGFloat {
        min(UIScreen.main.bounds.width - 32, 340)
    }

    @State private var sourceImage: UIImage?
    @State private var isLoading = true
    @State private var loadFailed = false
    @State private var isSaving = false
    @State private var alertMessage: String?

    /// 已提交的位移（点）与倍率。
    @State private var offset: CGSize = .zero
    @State private var scale: CGFloat = 1.0
    /// 手势进行中的增量。
    @GestureState private var dragTranslation: CGSize = .zero
    @GestureState private var magnifyFactor: CGFloat = 1.0

    /// 最小倍率 1（图片按 scaledToFill 铺满裁剪框时正好盖住），最大 4 倍。
    private var minScale: CGFloat { 1.0 }
    private var maxScale: CGFloat { 4.0 }

    private var displayedScale: CGFloat {
        clampedScale(scale * magnifyFactor)
    }

    private var displayedOffset: CGSize {
        clampedOffset(
            CGSize(width: offset.width + dragTranslation.width,
                   height: offset.height + dragTranslation.height),
            scale: displayedScale
        )
    }

    private func clampedScale(_ value: CGFloat) -> CGFloat {
        min(max(value, minScale), maxScale)
    }

    /// 位移不能把图片拖出裁剪框：按显示尺寸分轴算上限。
    /// 之前用 (cropSize * scale - cropSize) / 2 做两个轴的上限，
    /// 默认倍率 1 时上限是 0，拖动完全没反应——哪怕图片是非正方形、
    /// 框外有可拖的余量（2026-12-02 用户实报「头像也无法裁剪」）。
    private func clampedOffset(_ value: CGSize, scale: CGFloat) -> CGSize {
        guard let source = sourceImage else { return .zero }
        // 基础铺满倍率：图片按 scaledToFill 铺进裁剪框时，
        // 每 1pt 原图对应 s0 pt 显示尺寸。
        let total = (cropSize / min(source.size.width, source.size.height)) * scale
        let dispWidth = source.size.width * total
        let dispHeight = source.size.height * total
        let maxOffsetX = max(0, (dispWidth - cropSize) / 2)
        let maxOffsetY = max(0, (dispHeight - cropSize) / 2)
        return CGSize(
            width: min(max(value.width, -maxOffsetX), maxOffsetX),
            height: min(max(value.height, -maxOffsetY), maxOffsetY)
        )
    }

    /// 取图地址：有 fileId 时静态用 croppingImageURL、动态用
    /// videoReduceImageURL；fileId 为空时退回 previewURL / thumbURL。
    private func imageURL() -> URL? {
        if let fileId = item.fileId, !fileId.isEmpty {
            if item.isVideo {
                return HaoAPI.videoReduceImageURL(fileId: fileId)
            }
            return HaoAPI.croppingImageURL(fileId: fileId)
        }
        return item.previewURL ?? item.thumbURL
    }

    /// 裁剪框内当前显示的正方形图：预览与导出共用。
    private var croppedImage: UIImage? {
        guard let source = sourceImage else { return nil }
        // 基础铺满倍率：图片按 scaledToFill 铺进裁剪框时，
        // 每 1pt 原图对应 s0 pt 显示尺寸。
        let s0 = cropSize / min(source.size.width, source.size.height)
        let total = s0 * displayedScale
        let dispWidth = source.size.width * total
        let dispHeight = source.size.height * total
        // 裁剪框在放大后图片坐标系里的左上角（图片中心 + 位移）。
        let visibleX = dispWidth / 2 - cropSize / 2 - displayedOffset.width
        let visibleY = dispHeight / 2 - cropSize / 2 - displayedOffset.height
        var rect = CGRect(
            x: visibleX / total,
            y: visibleY / total,
            width: cropSize / total,
            height: cropSize / total
        )
        rect.origin.x = min(max(rect.origin.x, 0), source.size.width - rect.width)
        rect.origin.y = min(max(rect.origin.y, 0), source.size.height - rect.height)
        let renderer = UIGraphicsImageRenderer(size: rect.size)
        return renderer.image { _ in
            source.draw(at: CGPoint(x: -rect.origin.x, y: -rect.origin.y))
        }
    }

    var body: some View {
        // 不用 ScrollView：竖向拖动会被 ScrollView 抢走；内容约 600pt，
        // 正常手机不用滚动。
        VStack(spacing: 20) {
                if isLoading {
                    ProgressView("正在取图…")
                        .frame(width: cropSize, height: cropSize)
                } else if loadFailed {
                    VStack(spacing: 12) {
                        Image(systemName: "photo")
                            .font(.largeTitle)
                            .foregroundColor(.secondary)
                        Text("取图失败，请重试")
                            .foregroundColor(.secondary)
                        Button("重试") {
                            Task { await loadImage() }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .frame(width: cropSize, height: cropSize)
                } else if let sourceImage {
                    ZStack {
                        Color.black
                        Image(uiImage: sourceImage)
                            .resizable()
                            .scaledToFill()
                            .frame(width: cropSize, height: cropSize)
                            .scaleEffect(displayedScale)
                            .offset(displayedOffset)
                    }
                    .frame(width: cropSize, height: cropSize)
                    .clipped()
                    .overlay(
                        Rectangle()
                            .stroke(Color.white, lineWidth: 2)
                    )
                    .gesture(dragGesture)
                    .simultaneousGesture(magnifyGesture)
                }

                Text("拖动移动图片，双指缩放")
                    .font(.caption)
                    .foregroundColor(.secondary)

                // 三档圆形预览：大 / 中 / 小，实时显示裁剪框内的内容。
                HStack(spacing: 24) {
                    previewCircle(size: 72)
                    previewCircle(size: 48)
                    previewCircle(size: 32)
                }

                Button {
                    Task { await saveAvatar() }
                } label: {
                    if isSaving {
                        ProgressView()
                    } else {
                        Text("保存头像到相册")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(sourceImage == nil || isSaving)
            }
            .padding()
            .frame(maxWidth: .infinity)
        .navigationTitle("裁剪头像")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await loadImage()
        }
        .alert(
            alertMessage ?? "",
            isPresented: Binding(
                get: { alertMessage != nil },
                set: { if !$0 { alertMessage = nil } }
            )
        ) {
            Button("好", role: .cancel) {}
        }
    }

    private func previewCircle(size: CGFloat) -> some View {
        Group {
            if let croppedImage {
                Image(uiImage: croppedImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(Circle())
            } else {
                Circle()
                    .fill(Color.gray.opacity(0.2))
                    .frame(width: size, height: size)
            }
        }
    }

    private var dragGesture: some Gesture {
        DragGesture()
            .updating($dragTranslation) { value, state, _ in
                state = value.translation
            }
            .onEnded { value in
                // 钳制用当前显示倍率（displayedScale），不要用已提交的 scale。
                offset = clampedOffset(
                    CGSize(width: offset.width + value.translation.width,
                           height: offset.height + value.translation.height),
                    scale: displayedScale
                )
            }
    }

    private var magnifyGesture: some Gesture {
        MagnificationGesture()
            .updating($magnifyFactor) { value, state, _ in
                state = value
            }
            .onEnded { value in
                let newScale = clampedScale(scale * value)
                scale = newScale
                offset = clampedOffset(offset, scale: newScale)
            }
    }

    private func loadImage() async {
        isLoading = true
        loadFailed = false
        sourceImage = nil
        offset = .zero
        scale = 1.0
        defer { isLoading = false }
        guard let url = imageURL() else {
            loadFailed = true
            return
        }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            guard let image = UIImage(data: data) else {
                loadFailed = true
                return
            }
            sourceImage = image
        } catch {
            loadFailed = true
        }
    }

    /// 导出：裁剪出的正方形图按 1024×1024 渲染，右下角加水印
    ///「哲风壁纸」（绿色，约 28pt，距右下边缘各 24pt），存相册；
    /// 成功后记一次头像下载（失败也不报错）。
    private func saveAvatar() async {
        guard let cropped = croppedImage, !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        let size: CGFloat = 1024
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size))
        let finalImage = renderer.image { _ in
            cropped.draw(in: CGRect(x: 0, y: 0, width: size, height: size))
            let watermark = "哲风壁纸"
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 28, weight: .semibold),
                .foregroundColor: UIColor.systemGreen,
            ]
            let textSize = watermark.size(withAttributes: attributes)
            watermark.draw(
                at: CGPoint(x: size - 24 - textSize.width, y: size - 24 - textSize.height),
                withAttributes: attributes
            )
        }
        guard let data = finalImage.pngData() else {
            alertMessage = "保存失败，请重试"
            return
        }
        do {
            try await PhotoSaver.saveImageData(data)
            await HaoAPI.recordAvatarDownload(wtId: item.wtId)
            alertMessage = "头像已保存到相册"
        } catch {
            alertMessage = error.localizedDescription
        }
    }
}
