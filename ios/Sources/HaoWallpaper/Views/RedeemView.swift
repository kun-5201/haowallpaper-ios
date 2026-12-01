import SwiftUI

/// 兑换码（G25）：POST /pc/public/convert，{code} 明文不加密，登录态。
/// 成功返回 1。兑换码一般来自抖音抽奖等活动，兑换后权益挂到当前账号。
struct RedeemView: View {
    @EnvironmentObject private var authStore: AuthStore
    @Environment(\.dismiss) private var dismiss

    @State private var code: String = ""
    @State private var isRedeeming = false
    @State private var message: String? = nil

    var body: some View {
        Form {
            Section {
                TextField("输入兑换码", text: $code)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button {
                    Task { await redeem() }
                } label: {
                    HStack {
                        if isRedeeming { ProgressView() }
                        Text("兑换")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(isRedeeming || code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } header: {
                Text("兑换码")
            } footer: {
                Text("兑换码一般来自抖音抽奖等活动。兑换成功后权益挂到当前登录的账号。")
            }

            if let message {
                Section {
                    Text(message)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
            }

            if !authStore.isLoggedIn {
                Section {
                    Text("兑换需要登录。")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
            }
        }
        .navigationTitle("兑换码")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func redeem() async {
        guard !isRedeeming else { return }
        guard authStore.isLoggedIn else {
            message = "请先登录"
            return
        }
        isRedeeming = true
        message = nil
        defer { isRedeeming = false }
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let ok = try await HaoAPI.redeemCode(trimmed)
            if ok {
                message = "兑换成功，权益已到账"
                code = ""
            } else {
                message = "兑换失败：站方没有返回成功，请检查兑换码是否正确"
            }
        } catch let error as APIError {
            message = error.errorDescription
        } catch {
            message = error.localizedDescription
        }
    }
}
