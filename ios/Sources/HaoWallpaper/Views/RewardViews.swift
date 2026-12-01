import PhotosUI
import SwiftUI

/// 打赏设置页（G15）：我的打赏设置（/pc/reward/my）+ 渠道开关 + 赞赏二维码上传
///（/pc/reward/uploadImg）+ 保存（/pc/reward/save）/ 删除（/pc/reward/delete）。
/// 响应形状未实测：按原始 JSON 宽容解析，解析不到就显示“暂不可用”，不编数据。
/// 保存时把解析到的原始字段原样回传，只改用户动过的开关和图片。
struct RewardSettingsView: View {
    @EnvironmentObject private var authStore: AuthStore

    @State private var rawDict: [String: Any]? = nil
    @State private var channels: [RewardChannel] = []
    @State private var isLoading = false
    @State private var loadFailed = false
    @State private var didLoad = false
    @State private var isSaving = false
    @State private var message: String? = nil

    @State private var pickerItemsByChannel: [String: [PhotosPickerItem]] = [:]
    @State private var uploadingChannel: String? = nil

    var body: some View {
        Group {
            if !authStore.isLoggedIn {
                LoginRequiredView(message: "登录后管理打赏设置")
            } else if isLoading, rawDict == nil {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if loadFailed, rawDict == nil {
                VStack(spacing: 12) {
                    Image(systemName: "gift")
                        .font(.largeTitle)
                        .foregroundColor(.secondary)
                    Text("打赏设置暂不可用")
                        .foregroundColor(.secondary)
                    Button("重试") {
                        Task { await load() }
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                contentView
            }
        }
        .navigationTitle("打赏设置")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if !didLoad {
                didLoad = true
                await load()
            }
        }
    }

    /// 每个渠道自己的 PhotosPicker 选择器：选完图就上传到该渠道。
    private func pickerBinding(for channel: RewardChannel) -> Binding<[PhotosPickerItem]> {
        Binding(
            get: { pickerItemsByChannel[channel.key] ?? [] },
            set: { newValue in
                pickerItemsByChannel[channel.key] = newValue
                if let item = newValue.first {
                    Task { await uploadQR(item: item, channelKey: channel.key) }
                }
            }
        )
    }

    private var contentView: some View {
        Form {
            Section {
                Text("开通后，你的壁纸详情页会显示打赏入口，别人扫码就能打赏你。渠道按站方给的列表显示，没有的渠道不显示。")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            if channels.isEmpty {
                Section {
                    Text("站方没有返回打赏渠道，可能是还没开通打赏，或接口变了。")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
            } else {
                ForEach(channels) { channel in
                    Section(channel.displayName) {
                        Toggle("开启打赏", isOn: binding(for: channel))
                        if let fileId = channel.imageFileId {
                            RemoteImageView(url: croppingURL(fileId))
                                .frame(width: 120, height: 120)
                                .cornerRadius(8)
                        }
                        PhotosPicker(
                            selection: pickerBinding(for: channel),
                            maxSelectionCount: 1,
                            matching: .images
                        ) {
                            Text(uploadingChannel == channel.key ? "上传中…" : "上传赞赏二维码")
                        }
                        .disabled(uploadingChannel != nil)
                    }
                }
            }

            if let message {
                Section {
                    Text(message)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
            }

            Section {
                Button {
                    Task { await save() }
                } label: {
                    HStack {
                        if isSaving { ProgressView() }
                        Text("保存设置")
                    }
                    .frame(maxWidth: .infinity)
                }
                .disabled(isSaving || rawDict == nil)
                if let id = RawJSON.string(rawDict ?? [:], keys: ["id"]) {
                    Button(role: .destructive) {
                        Task { await deleteReward(id: id) }
                    } label: {
                        Text("删除打赏设置")
                            .frame(maxWidth: .infinity)
                    }
                    .disabled(isSaving)
                }
            }
        }
    }

    private func binding(for channel: RewardChannel) -> Binding<Bool> {
        Binding(
            get: { channels.first { $0.key == channel.key }?.enabled ?? false },
            set: { newValue in
                if let index = channels.firstIndex(where: { $0.key == channel.key }) {
                    channels[index].enabled = newValue
                }
            }
        )
    }

    // MARK: - 加载 / 保存

    private func load() async {
        guard !isLoading else { return }
        isLoading = true
        loadFailed = false
        defer { isLoading = false }
        do {
            let raw = try await HaoAPI.fetchMyReward()
            guard let dict = raw as? [String: Any] else {
                loadFailed = true
                return
            }
            rawDict = dict
            channels = RewardChannel.parseAll(from: dict)
        } catch {
            loadFailed = true
        }
    }

    private func save() async {
        guard !isSaving, var dict = rawDict else { return }
        isSaving = true
        message = nil
        defer { isSaving = false }
        // 把用户改过的开关写回原始字段（按解析时的键回写）。
        RewardChannel.writeBack(channels, into: &dict)
        do {
            try await HaoAPI.saveReward(fields: dict)
            rawDict = dict
            message = "已保存"
        } catch let error as APIError {
            message = error.errorDescription
        } catch {
            message = error.localizedDescription
        }
    }

    private func deleteReward(id: String) async {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await HaoAPI.deleteReward(id: id)
            rawDict = nil
            channels = []
            message = "已删除打赏设置"
        } catch let error as APIError {
            message = error.errorDescription
        } catch {
            message = error.localizedDescription
        }
    }

    private func uploadQR(item: PhotosPickerItem, channelKey: String) async {
        guard uploadingChannel == nil,
              let data = try? await item.loadTransferable(type: Data.self),
              let uiImage = UIImage(data: data),
              let jpeg = uiImage.jpegData(compressionQuality: 0.9)
        else {
            pickerItemsByChannel[channelKey] = []
            return
        }
        pickerItemsByChannel[channelKey] = []
        uploadingChannel = channelKey
        defer { uploadingChannel = nil }
        do {
            let result = try await HaoAPI.uploadRewardImage(fileData: jpeg, filename: "reward.jpg", mimeType: "image/jpeg")
            let dict = result as? [String: Any] ?? [:]
            if let fileId = RawJSON.string(dict, keys: ["fileId", "imgId", "id"])
                ?? (result as? String) {
                if let index = channels.firstIndex(where: { $0.key == channelKey }) {
                    channels[index].imageFileId = fileId
                }
                message = "二维码已上传，点保存后生效"
            } else {
                message = "二维码上传成功，但站方没返回图片 id，保存时可能不生效"
            }
        } catch let error as APIError {
            message = error.errorDescription
        } catch {
            message = error.localizedDescription
        }
    }
}

/// 打赏渠道（从 /pc/reward/my 的原始 JSON 里解析）：
/// 渠道键 wechat / alipay / qq / unionpay / other，字段按常见键解。
private struct RewardChannel: Identifiable {
    var key: String
    var enabled: Bool
    var imageFileId: String?
    /// 回写用的原始键（解析时记下来，保存时原样写回去）。
    var enabledKey: String
    var imageKey: String

    var id: String { key }

    var displayName: String {
        switch key {
        case "wechat": return "微信"
        case "alipay": return "支付宝"
        case "qq": return "QQ"
        case "unionpay": return "云闪付"
        default: return key
        }
    }

    static func parseAll(from dict: [String: Any]) -> [RewardChannel] {
        // 先找 channels / items / list 数组。
        var result: [RewardChannel] = []
        if let array = RawJSON.array(dict) {
            for item in array {
                if let channel = parseOne(item) { result.append(channel) }
            }
            return result
        }
        // 再试 dict 里每个渠道键本身就是对象的情况。
        for key in ["wechat", "alipay", "qq", "unionpay", "other"] {
            if let sub = dict[key] as? [String: Any],
               let channel = parseOne(sub, forcedKey: key) {
                result.append(channel)
            } else if let enabled = dict[key] as? Bool {
                result.append(RewardChannel(key: key, enabled: enabled, imageFileId: nil, enabledKey: key, imageKey: ""))
            }
        }
        return result
    }

    private static func parseOne(_ dict: [String: Any], forcedKey: String? = nil) -> RewardChannel? {
        let key = forcedKey ?? RawJSON.string(dict, keys: ["channel", "type", "key"]) ?? ""
        guard !key.isEmpty else { return nil }
        let enabled = RawJSON.bool(dict, keys: ["enabled", "open", "active", "isOpen"]) ?? false
        let imageFileId = RawJSON.string(dict, keys: ["imageFileId", "fileId", "qrCode", "image", "imgId"])
        return RewardChannel(key: key, enabled: enabled, imageFileId: imageFileId, enabledKey: "enabled", imageKey: "imageFileId")
    }

    /// 把开关状态写回原始 dict（按渠道键找子对象写 enabled，找不到就不写）。
    static func writeBack(_ channels: [RewardChannel], into dict: inout [String: Any]) {
        for channel in channels {
            if var sub = dict[channel.key] as? [String: Any] {
                sub[channel.enabledKey] = channel.enabled
                if let imageFileId = channel.imageFileId, !channel.imageKey.isEmpty {
                    sub[channel.imageKey] = imageFileId
                }
                dict[channel.key] = sub
            } else {
                dict[channel.key] = channel.enabled
            }
        }
    }
}
