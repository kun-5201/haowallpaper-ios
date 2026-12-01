import SwiftUI

/// 任务中心的一条任务（只读展示用，字段全部来自服务端原始 JSON，
/// 缺哪个字段就少显示那一行，不编假任务、不写死任务名）。
private struct TaskCenterItem {
    var title: String
    var desc: String?
    var reward: String?
    var status: String?
}

/// 任务中心（只读列表）：调 fetchTaskCenterRaw() 拿原始 JSON，
/// 用 JSONSerialization 宽容解析。
/// 没有自己的 NavigationStack，靠祖先（ProfileView）的栈。
struct TaskCenterView: View {
    @State private var items: [TaskCenterItem]? = nil
    @State private var isLoading = false
    @State private var loadFailed = false

    var body: some View {
        Group {
            if isLoading, items == nil {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if loadFailed || items == nil {
                VStack(spacing: 12) {
                    Image(systemName: "list.clipboard")
                        .font(.largeTitle)
                        .foregroundColor(.secondary)
                    Text("任务中心暂不可用")
                        .foregroundColor(.secondary)
                    Button("重试") {
                        Task { await load() }
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let items, items.isEmpty {
                Text("暂无任务")
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let items {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(item.title)
                                    .font(.subheadline)
                                if let desc = item.desc, !desc.isEmpty {
                                    Text(desc)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                HStack(spacing: 12) {
                                    if let reward = item.reward, !reward.isEmpty {
                                        Text("奖励：\(reward)")
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                    }
                                    if let status = item.status, !status.isEmpty {
                                        Text(status)
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                    }
                                }
                            }
                            .padding(.vertical, 10)
                            Divider()
                        }
                    }
                    .padding(.horizontal)
                }
                // iOS 26 悬浮 tab 栏会盖住底部内容，留出 88pt。
                .safeAreaInset(edge: .bottom) {
                    Color.clear.frame(height: 88)
                }
            }
        }
        .navigationTitle("任务中心")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await load()
        }
    }

    private func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        loadFailed = false
        do {
            let raw = try await HaoAPI.fetchTaskCenterRaw()
            if let parsed = Self.parseTasks(from: raw) {
                items = parsed
            } else {
                loadFailed = true
            }
        } catch {
            loadFailed = true
        }
    }

    /// 宽容地找任务数组：顶层就是数组就直接用；
    /// 是字典就依次试 tasks / list / data / items 键，哪个是数组用哪个。
    /// 数组元素是字典的，取 title/name、desc/description、reward、
    /// status/state 拼展示。
    private static func parseTasks(from raw: Any) -> [TaskCenterItem]? {
        let json: Any
        if let data = raw as? Data {
            guard let obj = try? JSONSerialization.jsonObject(with: data) else { return nil }
            json = obj
        } else if let text = raw as? String,
                  let data = text.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) {
            json = obj
        } else {
            json = raw
        }
        let array: [[String: Any]]?
        if let arr = json as? [[String: Any]] {
            array = arr
        } else if let dict = json as? [String: Any] {
            var found: [[String: Any]]? = nil
            for key in ["tasks", "list", "data", "items"] {
                if let arr = dict[key] as? [[String: Any]] {
                    found = arr
                    break
                }
            }
            array = found
        } else {
            array = nil
        }
        guard let array else { return nil }
        return array.map { dict in
            TaskCenterItem(
                title: stringField(dict, keys: ["title", "name"]) ?? "任务",
                desc: stringField(dict, keys: ["desc", "description"]),
                reward: stringField(dict, keys: ["reward"]),
                status: stringField(dict, keys: ["status", "state"])
            )
        }
    }

    private static func stringField(_ dict: [String: Any], keys: [String]) -> String? {
        for key in keys {
            if let value = dict[key] as? String, !value.isEmpty {
                return value
            }
            if let value = dict[key] as? NSNumber {
                return value.stringValue
            }
        }
        return nil
    }
}
