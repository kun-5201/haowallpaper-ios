import SwiftUI

/// 我的投稿管理（G9）：我的投稿数据（getUserPostsData）+ 待审核壁纸
///（getMyPendingWallpaperList）+ 待审核帖子（getMyPendingPostsList），
///审核中 / 已下架 / 已删除按站方给的状态文案显示，可删除分享图 / 帖子。
/// 响应形状未完全实测：按原始 JSON 宽容解析，解析不到就显示“暂不可用”，不编数据。
struct MyPostsView: View {
    @EnvironmentObject private var authStore: AuthStore

    @State private var rawData: Any? = nil
    @State private var pendingWallpapers: [[String: Any]] = []
    @State private var pendingPosts: [[String: Any]] = []
    @State private var isLoading = false
    @State private var loadFailed = false
    @State private var didLoad = false

    @State private var deletingKey: String? = nil
    @State private var confirmDelete: (kind: String, key: String, title: String)? = nil
    @State private var alertMessage: String? = nil

    var body: some View {
        Group {
            if !authStore.isLoggedIn {
                LoginRequiredView(message: "登录后查看我的投稿")
            } else if isLoading, rawData == nil {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if loadFailed, rawData == nil {
                VStack(spacing: 12) {
                    Image(systemName: "tray")
                        .font(.largeTitle)
                        .foregroundColor(.secondary)
                    Text("我的投稿暂不可用")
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
        .navigationTitle("我的投稿")
        .navigationBarTitleDisplayMode(.inline)
        .alert(
            "提示",
            isPresented: Binding(
                get: { alertMessage != nil },
                set: { if !$0 { alertMessage = nil } }
            )
        ) {
            Button("好", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
        .alert(
            "确认删除",
            isPresented: Binding(
                get: { confirmDelete != nil },
                set: { if !$0 { confirmDelete = nil } }
            ),
            presenting: confirmDelete
        ) { item in
            Button("删除", role: .destructive) {
                Task { await delete(item: item) }
            }
            Button("取消", role: .cancel) {}
        } message: { item in
            Text("确定删除「\(item.title)」吗？删除后不可恢复。")
        }
        .task {
            if !didLoad {
                didLoad = true
                await load()
            }
        }
    }

    private var contentView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let dict = rawData as? [String: Any] {
                    summarySection(dict: dict)
                }
                if !pendingWallpapers.isEmpty {
                    pendingSection(title: "待审核壁纸", items: pendingWallpapers, kind: "wallpaper")
                }
                if !pendingPosts.isEmpty {
                    pendingSection(title: "待审核帖子", items: pendingPosts, kind: "post")
                }
                if pendingWallpapers.isEmpty && pendingPosts.isEmpty {
                    Text("没有待审核的投稿")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                Text("审核中 / 已下架 / 已删除的状态以站方返回为准；发布后一般一个工作日内出审核结果。")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding()
        }
        // iOS 26 悬浮 tab 栏会盖住底部内容，留出 88pt。
        .safeAreaInset(edge: .bottom) {
            Color.clear.frame(height: 88)
        }
    }

    /// 我的投稿数据里的计数（有哪个显示哪个，缺字段不显示）。
    private func summarySection(dict: [String: Any]) -> some View {
        let counts: [(String, Int?)] = [
            ("壁纸", RawJSON.int(dict, keys: ["wallpaperCount", "totalWallpapers", "wtCount"])),
            ("帖子", RawJSON.int(dict, keys: ["postsCount", "ptCount"])),
            ("待审核", RawJSON.int(dict, keys: ["pendingCount"])),
            ("已下架", RawJSON.int(dict, keys: ["offlineCount"])),
            ("已删除", RawJSON.int(dict, keys: ["deletedCount"])),
        ]
        let shown = counts.filter { $0.1 != nil }
        return Group {
            if !shown.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("投稿统计")
                        .font(.headline)
                    HStack(spacing: 20) {
                        ForEach(Array(shown.enumerated()), id: \.offset) { _, item in
                            VStack(spacing: 2) {
                                Text("\(item.1 ?? 0)")
                                    .font(.subheadline)
                                    .fontWeight(.semibold)
                                Text(item.0)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }
            }
        }
    }

    private func pendingSection(title: String, items: [[String: Any]], kind: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                let itemTitle = RawJSON.string(item, keys: ["title", "postsTitle", "name"])
                    ?? RawJSON.string(item, keys: ["wtId", "ptId"]) ?? "投稿"
                let status = RawJSON.string(item, keys: ["statusText", "status", "stateText", "state"])
                let createTime = RawJSON.string(item, keys: ["createTime", "time"])
                let key = RawJSON.string(item, keys: ["wtId", "ptId", "id"]) ?? ""
                HStack(spacing: 10) {
                    if let fileId = RawJSON.string(item, keys: ["fileId", "thumbPath", "previewPath"]) {
                        RemoteImageView(url: croppingURL(fileId))
                            .frame(width: 56, height: 56)
                            .cornerRadius(8)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(itemTitle)
                            .font(.subheadline)
                            .lineLimit(2)
                        HStack(spacing: 12) {
                            if let status, !status.isEmpty {
                                Text(status)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            if let createTime, !createTime.isEmpty {
                                Text(createTime)
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                    Spacer()
                    Button {
                        confirmDelete = (kind: kind, key: key, title: itemTitle)
                    } label: {
                        if deletingKey == key {
                            ProgressView()
                        } else {
                            Text("删除")
                                .font(.subheadline)
                                .foregroundColor(.red)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(deletingKey != nil || key.isEmpty)
                }
                Divider()
            }
        }
    }

    // MARK: - 加载 / 删除

    private func load() async {
        guard !isLoading else { return }
        isLoading = true
        loadFailed = false
        defer { isLoading = false }
        do {
            rawData = try await HaoAPI.fetchMyPostsData()
        } catch {
            loadFailed = true
        }
        // 待审核列表失败不阻塞主数据，空着就行。
        if let raw = try? await HaoAPI.fetchMyPendingWallpapers() {
            pendingWallpapers = RawJSON.array(raw) ?? []
        }
        if let raw = try? await HaoAPI.fetchMyPendingPosts() {
            pendingPosts = RawJSON.array(raw) ?? []
        }
    }

    private func delete(item: (kind: String, key: String, title: String)) async {
        guard deletingKey == nil else { return }
        deletingKey = item.key
        defer { deletingKey = nil }
        do {
            if item.kind == "wallpaper" {
                try await HaoAPI.deleteMyWallpaper(wtId: item.key)
                pendingWallpapers.removeAll { RawJSON.string($0, keys: ["wtId", "id"]) == item.key }
            } else if let ptId = Int(item.key) {
                try await HaoAPI.deleteMyPosts(ptId: ptId)
                pendingPosts.removeAll { RawJSON.string($0, keys: ["ptId", "id"]) == item.key }
            }
            alertMessage = "已删除"
        } catch let error as APIError {
            alertMessage = error.errorDescription
        } catch {
            alertMessage = error.localizedDescription
        }
    }
}
