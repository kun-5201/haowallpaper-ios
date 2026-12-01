import SwiftUI

/// v2.1 共用小组件：头像、未登录提示。

/// 头像（fileId 走裁剪图直链；为空或加载失败显示占位）。
struct AvatarImage: View {
    let fileId: String?
    let size: CGFloat

    var body: some View {
        if let url = croppingURL(fileId) {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image
                        .resizable()
                        .scaledToFill()
                default:
                    Image(systemName: "person.circle.fill")
                        .resizable()
                        .foregroundColor(.secondary)
                }
            }
            .frame(width: size, height: size)
            .clipShape(Circle())
        } else {
            Image(systemName: "person.circle.fill")
                .resizable()
                .frame(width: size, height: size)
                .foregroundColor(.secondary)
        }
    }
}

/// 未登录提示 + 登录按钮（自带 WeChatLoginView sheet）。
/// 用于登录态页面（通知、我的投稿、发帖等）未登录时的占位。
struct LoginRequiredView: View {
    let message: String

    @State private var showLogin = false

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "person.crop.circle.badge.questionmark")
                .font(.largeTitle)
                .foregroundColor(.secondary)
            Text(message)
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
            Button("登录（微信扫码）") {
                showLogin = true
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sheet(isPresented: $showLogin) {
            WeChatLoginView()
        }
    }
}

/// 从原始 JSON（Any）里尽量解出一个模型数组：
/// 本身是数组，或 dict 里 list/tasks/items/data 任一键是数组。
/// 解不出来返回 []（调用方隐藏该区，不编数据）。
func decodeRawArray<T: Decodable>(_ raw: Any, as type: [T].Type = [T].self) -> [T] {
    let data: Data?
    if let array = raw as? [[String: Any]] {
        data = try? JSONSerialization.data(withJSONObject: array)
    } else if let dict = raw as? [String: Any] {
        var found: [[String: Any]]? = nil
        for key in ["list", "tasks", "items", "data", "records"] {
            if let array = dict[key] as? [[String: Any]] {
                found = array
                break
            }
        }
        data = found.flatMap { try? JSONSerialization.data(withJSONObject: $0) }
    } else if let string = raw as? String {
        data = string.data(using: .utf8)
    } else if let rawData = raw as? Data {
        data = rawData
    } else {
        data = nil
    }
    guard let data else { return [] }
    return (try? JSONDecoder().decode([T].self, from: data)) ?? []
}
