import PhotosUI
import SwiftUI

/// 发帖（G4）：类型日常/求助（分享帖站方暂时发不了，置灰并注明）、
/// 原创/二创、标题 5–25 字、正文 ≤300 字、配图（日常最多 5 张、分享/求助最多 12 张，
/// 每张最多 6 个关键词）、草稿存本地（站方 draft 格式 {version:1, revision:1, data}）。
/// 求助模式（helpPtId 非空）：给求助帖传图，body 用 fromHelpIssue {ptId, wallpaperData}。
/// 提交前先调 getUserPostsData 查账号社区限制状态（站方 issue 页就是这么做的，
/// 拿不到状态就先不发）；发完站方要审一个工作日，通过后才公开。
struct IssuePostView: View {
    /// 求助模式：要帮助的求助帖 ptId。非空时只发求助图，不填标题。
    var helpPtId: Int? = nil

    @Environment(\.dismiss) private var dismiss

    @State private var postsType = 2
    @State private var originType = 0
    @State private var title = ""
    @State private var content = ""
    @State private var images: [DraftImage] = []
    @State private var pickerItems: [PhotosPickerItem] = []

    @State private var isUploading = false
    @State private var isSubmitting = false
    @State private var message: String? = nil
    @State private var didLoadDraft = false

    private var isHelpMode: Bool { helpPtId != nil }

    private var maxImages: Int {
        if isHelpMode { return 12 }
        return postsType == 1 ? 12 : 5
    }

    private var titleValid: Bool {
        isHelpMode || (title.count >= 5 && title.count <= 25)
    }

    private var contentValid: Bool { content.count <= 300 }

    private var canSubmit: Bool {
        !isSubmitting && !isUploading && titleValid && contentValid
            && (!isHelpMode || !images.isEmpty)
            && images.allSatisfy { $0.keywordsArray.count <= 6 }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if isHelpMode {
                        Text("给求助帖传图：你发的壁纸也会按社区规范审核，通过后出现在求助帖下方。")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    } else {
                        typeSection
                        originSection
                        titleSection
                        contentSection
                    }

                    imagesSection

                    if let message {
                        Text(message)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }

                    Button {
                        Task { await submit() }
                    } label: {
                        HStack {
                            if isSubmitting || isUploading { ProgressView() }
                            Text(isSubmitting ? "发布中…" : isUploading ? "正在上传图片…" : "发布")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!canSubmit)

                    Button("保存草稿") {
                        saveDraft()
                        message = "草稿已保存，下次打开发帖页会自动恢复"
                    }
                    .buttonStyle(.bordered)

                    Text("发布后会经过机器审核与人工复核，通过后才会公开，一般一个工作日内出结果。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding()
            }
            .navigationTitle(isHelpMode ? "帮助求助帖" : "发帖")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            .task {
                if !didLoadDraft {
                    didLoadDraft = true
                    if isHelpMode { postsType = 3 }
                    loadDraft()
                }
            }
            .onChange(of: pickerItems) { _ in
                Task { await loadPickedImages() }
            }
        }
    }

    // MARK: - 表单区

    private var typeSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("类型")
                .font(.subheadline)
            HStack(spacing: 8) {
                typeChip(title: "日常", value: 2)
                typeChip(title: "求助", value: 3)
                Button {
                    // 分享帖站方暂时发不了（issue 时站方会报错），先置灰。
                } label: {
                    Text("分享（站方暂时发不了）")
                        .font(.caption)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.gray.opacity(0.1))
                        .foregroundColor(.secondary)
                        .cornerRadius(12)
                }
                .buttonStyle(.plain)
                .disabled(true)
            }
            Text("分享：发壁纸，一帖最多 12 张，每张填关键词，并如实标注来源；日常：聊天、晒桌面、讨论，最多配 5 张图，配图不进壁纸库；求助：找某张图、找原图、找同款。")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

    private func typeChip(title: String, value: Int) -> some View {
        Button {
            postsType = value
        } label: {
            Text(title)
                .font(.caption)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(postsType == value ? Color.accentColor.opacity(0.2) : Color.gray.opacity(0.15))
                .cornerRadius(12)
        }
        .buttonStyle(.plain)
    }

    private var originSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("来源")
                .font(.subheadline)
            HStack(spacing: 8) {
                Button {
                    originType = 0
                } label: {
                    Text("原创")
                        .font(.caption)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(originType == 0 ? Color.accentColor.opacity(0.2) : Color.gray.opacity(0.15))
                        .cornerRadius(12)
                }
                .buttonStyle(.plain)
                Button {
                    originType = 1
                } label: {
                    Text("二创 / 转载")
                        .font(.caption)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(originType == 1 ? Color.accentColor.opacity(0.2) : Color.gray.opacity(0.15))
                        .cornerRadius(12)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var titleSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("标题（5–25 字）")
                .font(.subheadline)
            TextField("写个标题", text: $title)
                .textFieldStyle(.roundedBorder)
            if !title.isEmpty && !titleValid {
                Text("标题要 5–25 字，现在 \(title.count) 字")
                    .font(.caption)
                    .foregroundColor(.red)
            }
        }
    }

    private var contentSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("正文（最多 300 字）")
                .font(.subheadline)
            TextField("说点什么…", text: $content, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(4...8)
            Text("\(content.count)/300")
                .font(.caption)
                .foregroundColor(contentValid ? .secondary : .red)
        }
    }

    private var imagesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("配图（\(images.count)/\(maxImages)）")
                    .font(.subheadline)
                Spacer()
                PhotosPicker(selection: $pickerItems, maxSelectionCount: maxImages, matching: .images) {
                    Label("添加图片", systemImage: "photo.on.rectangle.angled")
                        .font(.subheadline)
                }
                .disabled(images.count >= maxImages)
            }
            if !images.isEmpty {
                ForEach(images) { draft in
                    draftImageRow(draft)
                }
                Text("每张图最多 6 个关键词，用逗号或空格隔开。")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }

    private func draftImageRow(_ draft: DraftImage) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 10) {
                if let image = draft.image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 72, height: 72)
                        .clipped()
                        .cornerRadius(8)
                } else if let fileId = draft.fileId {
                    RemoteImageView(url: croppingURL(fileId))
                        .frame(width: 72, height: 72)
                        .cornerRadius(8)
                }
                VStack(alignment: .leading, spacing: 4) {
                    TextField("关键词（最多 6 个）", text: binding(for: draft, keyPath: \.keywords))
                        .textFieldStyle(.roundedBorder)
                        .font(.subheadline)
                    if draft.uploaded {
                        Text("已上传")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    } else {
                        Text("待上传")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                Spacer()
                Button {
                    images.removeAll { $0.id == draft.id }
                } label: {
                    Image(systemName: "trash")
                        .foregroundColor(.red)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func binding(for draft: DraftImage, keyPath: WritableKeyPath<DraftImage, String>) -> Binding<String> {
        Binding(
            get: {
                images.first { $0.id == draft.id }?[keyPath: keyPath] ?? ""
            },
            set: { newValue in
                if let index = images.firstIndex(where: { $0.id == draft.id }) {
                    images[index][keyPath: keyPath] = newValue
                }
            }
        )
    }

    // MARK: - 图片

    private func loadPickedImages() async {
        var newImages: [DraftImage] = []
        for item in pickerItems {
            guard images.count + newImages.count < maxImages else { break }
            if let data = try? await item.loadTransferable(type: Data.self),
               let uiImage = UIImage(data: data) {
                newImages.append(DraftImage(image: uiImage))
            }
        }
        pickerItems = []
        images.append(contentsOf: newImages)
    }

    /// 上传还没上传过的图，返回 wallpaperData 数组。
    private func uploadPendingImages() async throws -> [[String: Any]] {
        var result: [[String: Any]] = []
        for index in images.indices {
            if images[index].uploaded, let imgId = images[index].imgId {
                result.append(wallpaperDataItem(for: images[index], imgId: imgId))
                continue
            }
            guard let uiImage = images[index].image,
                  let data = scaledJPEGData(for: uiImage) else {
                throw IssueError.imageDataFailed
            }
            let uploaded = try await HaoAPI.uploadWallpaper(
                fileData: data, filename: "wallpaper.jpg", mimeType: "image/jpeg"
            )
            let dict = uploaded as? [String: Any] ?? [:]
            let imgId = RawJSON.string(dict, keys: ["imgId", "fileId", "id"])
                ?? RawJSON.string((dict["data"] as? [String: Any]) ?? [:], keys: ["imgId", "fileId", "id"])
            guard let imgId, !imgId.isEmpty else {
                throw IssueError.uploadNoId
            }
            images[index].imgId = imgId
            images[index].fileId = RawJSON.string(dict, keys: ["fileId"]) ?? imgId
            images[index].ratioId = RawJSON.int(dict, keys: ["ratioId"]) ?? images[index].ratioId
            images[index].wallpaperType = RawJSON.int(dict, keys: ["wallpaperType", "type"]) ?? images[index].wallpaperType
            images[index].uploaded = true
            result.append(wallpaperDataItem(for: images[index], imgId: imgId))
        }
        return result
    }

    private func wallpaperDataItem(for draft: DraftImage, imgId: String) -> [String: Any] {
        [
            "imgId": imgId,
            "wallpaperType": draft.wallpaperType,
            "ratioId": draft.ratioId,
            "labelOff": 0,
            "lableNameList": draft.keywordsArray,
            "originType": originType,
        ]
    }

    /// 图片压到最长边 2048 再传（站方分享图要求横屏至少 1920×844，太小会被站方拒）。
    private func scaledJPEGData(for image: UIImage) -> Data? {
        let maxSide: CGFloat = 2048
        let width = image.size.width
        let height = image.size.height
        let longest = max(width, height)
        let scaled: UIImage
        if longest > maxSide {
            let scale = maxSide / longest
            let size = CGSize(width: width * scale, height: height * scale)
            UIGraphicsBeginImageContextWithOptions(size, false, 1.0)
            image.draw(in: CGRect(origin: .zero, size: size))
            scaled = UIGraphicsGetImageFromCurrentImageContext() ?? image
            UIGraphicsEndImageContext()
        } else {
            scaled = image
        }
        return scaled.jpegData(compressionQuality: 0.9)
    }

    // MARK: - 提交

    private func submit() async {
        guard canSubmit else { return }
        isSubmitting = true
        message = nil
        defer { isSubmitting = false }
        do {
            // 1. 社区限制状态检查（站方 issue 页先同步 viewerPostsData，拿不到就先不发）。
            let postsData = try await HaoAPI.fetchMyPostsData()
            if let dict = postsData as? [String: Any] {
                if RawJSON.bool(dict, keys: ["restricted", "banned", "muted"]) == true {
                    message = "账号目前处于受限状态，暂时不能发帖，请联系客服"
                    return
                }
                if RawJSON.bool(dict, keys: ["canIssue", "canPost"]) == false {
                    message = "账号目前不能发帖，请联系客服"
                    return
                }
            }
            // 2. 上传图片。
            isUploading = true
            let wallpaperData = try await uploadPendingImages()
            isUploading = false
            // 3. 发帖。
            if isHelpMode, let ptId = helpPtId {
                _ = try await HaoAPI.issuePost(body: ["ptId": ptId, "wallpaperData": wallpaperData])
            } else {
                let imgIds = images.compactMap { $0.imgId }
                _ = try await HaoAPI.issuePost(body: [
                    "postsType": postsType,
                    "postsTitle": title,
                    "postsContent": content,
                    "wallpaperData": wallpaperData,
                    "imgIds": imgIds,
                    "originType": originType,
                ])
            }
            clearDraft()
            message = "发布成功，正在审核，一般一个工作日内出结果"
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            dismiss()
        } catch let error as APIError {
            isUploading = false
            message = error.errorDescription
        } catch let error as IssueError {
            isUploading = false
            message = error.localizedDescription
        } catch {
            isUploading = false
            message = error.localizedDescription
        }
    }

    // MARK: - 草稿

    private static let draftKey = "hao.issueDraft.v1"

    private func saveDraft() {
        let data: [String: Any] = [
            "version": 1,
            "revision": 1,
            "data": [
                "postsType": postsType,
                "postsTitle": title,
                "postsContent": content,
                "originType": originType,
                "images": images.map { draft in
                    [
                        "imgId": draft.imgId ?? "",
                        "fileId": draft.fileId ?? "",
                        "ratioId": draft.ratioId,
                        "wallpaperType": draft.wallpaperType,
                        "keywords": draft.keywords,
                    ] as [String: Any]
                },
            ] as [String: Any],
        ]
        if let jsonData = try? JSONSerialization.data(withJSONObject: data),
           let jsonString = String(data: jsonData, encoding: .utf8) {
            UserDefaults.standard.set(jsonString, forKey: Self.draftKey)
        }
    }

    private func loadDraft() {
        guard !isHelpMode,
              let jsonString = UserDefaults.standard.string(forKey: Self.draftKey),
              let jsonData = jsonString.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
              let data = json["data"] as? [String: Any]
        else { return }
        postsType = RawJSON.int(data, keys: ["postsType"]) ?? 2
        title = RawJSON.string(data, keys: ["postsTitle"]) ?? ""
        content = RawJSON.string(data, keys: ["postsContent"]) ?? ""
        originType = RawJSON.int(data, keys: ["originType"]) ?? 0
        if let imageDicts = data["images"] as? [[String: Any]] {
            images = imageDicts.compactMap { dict in
                let fileId = RawJSON.string(dict, keys: ["fileId"])
                let imgId = RawJSON.string(dict, keys: ["imgId"])
                guard fileId != nil || imgId != nil else { return nil }
                return DraftImage(
                    image: nil,
                    fileId: fileId,
                    imgId: imgId,
                    ratioId: RawJSON.int(dict, keys: ["ratioId"]) ?? 0,
                    wallpaperType: RawJSON.int(dict, keys: ["wallpaperType"]) ?? 0,
                    keywords: RawJSON.string(dict, keys: ["keywords"]) ?? "",
                    uploaded: imgId != nil
                )
            }
        }
    }

    private func clearDraft() {
        UserDefaults.standard.removeObject(forKey: Self.draftKey)
    }
}

/// 发帖页的一张配图（本地图 + 上传后得到的 imgId/fileId）。
private struct DraftImage: Identifiable {
    let id = UUID()
    var image: UIImage?
    var fileId: String?
    var imgId: String?
    var ratioId: Int
    var wallpaperType: Int
    var keywords: String
    var uploaded: Bool

    init(image: UIImage? = nil, fileId: String? = nil, imgId: String? = nil,
         ratioId: Int = 0, wallpaperType: Int = 0, keywords: String = "", uploaded: Bool = false) {
        self.image = image
        self.fileId = fileId
        self.imgId = imgId
        // 宽图默认 1（宽屏）、竖图默认 2（竖屏）；上传返回会纠正。
        if ratioId == 0, let image {
            self.wallpaperType = image.size.width >= image.size.height ? 1 : 2
        } else {
            self.wallpaperType = wallpaperType
        }
        self.ratioId = ratioId
        self.keywords = keywords
        self.uploaded = uploaded
    }

    /// 关键词：逗号/空格/顿号分隔，最多 6 个。
    var keywordsArray: [String] {
        keywords
            .split(whereSeparator: { $0 == "," || $0 == "，" || $0 == "、" || $0.isWhitespace })
            .map(String.init)
            .filter { !$0.isEmpty }
    }
}

private enum IssueError: LocalizedError {
    case imageDataFailed
    case uploadNoId

    var errorDescription: String? {
        switch self {
        case .imageDataFailed: return "图片读取失败，请重新选图"
        case .uploadNoId: return "图片上传成功但站方没返回图片 id，请重试"
        }
    }
}
