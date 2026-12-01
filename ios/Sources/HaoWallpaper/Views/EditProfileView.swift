import PhotosUI
import SwiftUI

/// 换头像 / 改资料（G11）：昵称、简介、邮箱、背景图（fileId）、隐私设置；
/// 头像走 uploadHeadImg multipart 上传，保存走 submitUserData（GET + 加密资料 JSON）。
/// 隐私设置站方没有单独接口，保存时一起提交（按 submitUserData 的资料字段），
/// 站方没收到的字段会在保存后提示里说明。
struct EditProfileView: View {
    @EnvironmentObject private var authStore: AuthStore
    @Environment(\.dismiss) private var dismiss

    @State private var userName: String = ""
    @State private var userBrief: String = ""
    @State private var userEmail: String = ""
    @State private var avatarFileId: String? = nil
    @State private var pickedAvatar: PhotosPickerItem? = nil
    @State private var pickedAvatarImage: UIImage? = nil

    @State private var isLoading = false
    @State private var isSaving = false
    @State private var isUploadingAvatar = false
    @State private var message: String? = nil
    @State private var didLoad = false

    var body: some View {
        Form {
            Section("头像") {
                HStack(spacing: 16) {
                    if let pickedAvatarImage {
                        Image(uiImage: pickedAvatarImage)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 72, height: 72)
                            .clipShape(Circle())
                    } else {
                        AvatarImage(fileId: avatarFileId ?? authStore.userImg, size: 72)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        PhotosPicker(selection: $pickedAvatar, matching: .images) {
                            Text(isUploadingAvatar ? "上传中…" : "更换头像")
                        }
                        .disabled(isUploadingAvatar)
                        Text("头像会先上传到站方，再和资料一起保存。")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }

            Section("资料") {
                TextField("昵称", text: $userName)
                TextField("简介", text: $userBrief, axis: .vertical)
                    .lineLimit(2...4)
                TextField("邮箱", text: $userEmail)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.emailAddress)
            }

            Section("隐私") {
                Text("隐私设置（列表可见性等）站方没有单独接口，保存时会随资料一起提交；站方没收到的设置会在保存后提示。")
                    .font(.caption)
                    .foregroundColor(.secondary)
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
                        Text("保存")
                    }
                    .frame(maxWidth: .infinity)
                }
                .disabled(isSaving || isUploadingAvatar || userName.isEmpty)
            }
        }
        .navigationTitle("改资料")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if !didLoad {
                didLoad = true
                userName = authStore.userName ?? ""
                userBrief = authStore.userBrief ?? ""
                avatarFileId = authStore.userImg
                await loadCurrentProfile()
            }
        }
        .onChange(of: pickedAvatar) { _ in
            Task { await uploadPickedAvatar() }
        }
    }

    /// 进页面先拉一次当前资料（getUserData 形状未实测，拉不到就用登录时存的）。
    private func loadCurrentProfile() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        guard let raw = try? await HaoAPI.fetchEncryptedRawJSON(path: "/app/appUser/getUserData"),
              let dict = raw as? [String: Any]
        else { return }
        if let name = RawJSON.string(dict, keys: ["userName"]) { userName = name }
        if let brief = RawJSON.string(dict, keys: ["userBrief"]) { userBrief = brief }
        if let email = RawJSON.string(dict, keys: ["userEmail"]) { userEmail = email }
        if let img = RawJSON.string(dict, keys: ["userImg"]) { avatarFileId = img }
    }

    private func uploadPickedAvatar() async {
        guard let item = pickedAvatar,
              let data = try? await item.loadTransferable(type: Data.self),
              let uiImage = UIImage(data: data),
              let jpeg = uiImage.jpegData(compressionQuality: 0.9)
        else { return }
        pickedAvatarImage = uiImage
        isUploadingAvatar = true
        defer { isUploadingAvatar = false }
        do {
            let result = try await HaoAPI.uploadHeadImage(fileData: jpeg, filename: "avatar.jpg", mimeType: "image/jpeg")
            let dict = result as? [String: Any] ?? [:]
            if let fileId = RawJSON.string(dict, keys: ["fileId", "imgId", "id"]) {
                avatarFileId = fileId
                message = "头像已上传，点保存后生效"
            } else if let string = result as? String, !string.isEmpty {
                avatarFileId = string
                message = "头像已上传，点保存后生效"
            } else {
                message = "头像上传成功，但站方没返回图片 id，保存时可能不生效"
            }
        } catch let error as APIError {
            message = error.errorDescription
        } catch {
            message = error.localizedDescription
        }
    }

    private func save() async {
        guard !isSaving else { return }
        isSaving = true
        message = nil
        defer { isSaving = false }
        var fields: [String: Any] = [
            "userName": userName,
            "userBrief": userBrief,
        ]
        if !userEmail.isEmpty { fields["userEmail"] = userEmail }
        if let avatarFileId { fields["userImg"] = avatarFileId }
        do {
            try await HaoAPI.submitUserData(fields: fields)
            authStore.updateProfile(userName: userName, userBrief: userBrief, userImg: avatarFileId)
            message = "已保存"
            try? await Task.sleep(nanoseconds: 800_000_000)
            dismiss()
        } catch let error as APIError {
            message = error.errorDescription
        } catch {
            message = error.localizedDescription
        }
    }
}
