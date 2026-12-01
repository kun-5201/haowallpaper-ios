import SwiftUI

/// 消息通知页（G7）：6 个 tab——评论/回复 1、点赞/收藏 2、新增粉丝 3、
/// 收到帮助 0、我的通知 5、系统公告 4（站方通知页 JS 的 tab key）。
/// 列表是 getPostsList（type 4 系统公告匿名也能看，其余要登录）；
/// 我的通知走 userNotice/list。切换 tab 时调 lookNtfy 标记已读。
/// 未登录时除系统公告外都显示登录提示。
struct NotificationsView: View {
    @EnvironmentObject private var authStore: AuthStore

    @State private var selectedType = 1
    @State private var items: [NotificationItem] = []
    @State private var page = 1
    @State private var hasMore = true
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var errorMessage: String? = nil
    @State private var didLoad = false

    private static let tabs: [(type: Int, label: String)] = [
        (1, "评论/回复"), (2, "点赞/收藏"), (3, "新增粉丝"),
        (0, "收到帮助"), (5, "我的通知"), (4, "系统公告"),
    ]

    /// 系统公告（type 4）匿名也能看，其余要登录。
    private var requiresLogin: Bool { selectedType != 4 }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Self.tabs, id: \.type) { tab in
                        Button {
                            guard selectedType != tab.type else { return }
                            selectedType = tab.type
                            Task { await load(page: 1) }
                        } label: {
                            Text(tab.label)
                                .font(.subheadline)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(selectedType == tab.type ? Color.accentColor.opacity(0.2) : Color.gray.opacity(0.15))
                                .cornerRadius(14)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
            }
            Divider()
            listView
        }
        .navigationTitle("消息通知")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if !didLoad {
                didLoad = true
                await load(page: 1)
            }
        }
        .onChange(of: authStore.isLoggedIn) { _ in
            Task { await load(page: 1) }
        }
    }

    private var listView: some View {
        Group {
            if requiresLogin, !authStore.isLoggedIn {
                LoginRequiredView(message: "登录后查看通知")
            } else if isLoading, items.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage, items.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.largeTitle)
                        .foregroundColor(.secondary)
                    Text(errorMessage)
                        .multilineTextAlignment(.center)
                        .foregroundColor(.secondary)
                        .padding(.horizontal)
                    Button("重试") {
                        Task { await load(page: 1) }
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if items.isEmpty {
                Text("暂无通知")
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                            notificationRow(item: item)
                                .onAppear {
                                    if item.stableId == items.last?.stableId {
                                        Task { await loadMore() }
                                    }
                                }
                            Divider()
                        }
                        if isLoadingMore {
                            HStack {
                                Spacer()
                                ProgressView()
                                Spacer()
                            }
                            .padding(.vertical, 12)
                        } else if !hasMore {
                            Text("没有更多通知")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.vertical, 12)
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
    }

    private func notificationRow(item: NotificationItem) -> some View {
        HStack(alignment: .top, spacing: 10) {
            AvatarImage(fileId: item.userImg, size: 36)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    if let userName = item.userName, !userName.isEmpty {
                        Text(userName)
                            .font(.subheadline)
                            .fontWeight(.semibold)
                            .lineLimit(1)
                    }
                    if item.nctType == "4" {
                        Text("来自壁纸评论区")
                            .font(.caption2)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.gray.opacity(0.15))
                            .cornerRadius(6)
                    }
                    Spacer()
                    if let createTime = item.createTime, !createTime.isEmpty {
                        Text(createTime)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
                if let content = item.commentContent, !content.isEmpty {
                    Text(content)
                        .font(.subheadline)
                }
                if let postsTitle = item.postsTitle, !postsTitle.isEmpty {
                    Text("《\(postsTitle)》")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                if let reply = item.reply, !reply.isEmpty {
                    Text(reply)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
        }
        .padding(.vertical, 10)
    }

    // MARK: - 加载

    private func load(page targetPage: Int) async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let result: NotificationListResult
            if selectedType == 5 {
                result = try await HaoAPI.fetchUserNotices(page: targetPage)
            } else {
                result = try await HaoAPI.fetchNotifications(page: targetPage, type: selectedType)
            }
            if targetPage == 1 {
                items = result.list
            } else {
                items.append(contentsOf: result.list)
            }
            page = targetPage
            hasMore = result.hasMore ?? !result.list.isEmpty
            // 切换 tab 时标记已读（站方通知页就是这么做的）。
            if targetPage == 1 {
                if selectedType == 5 {
                    if let last = result.list.last, let id = last.id {
                        await HaoAPI.markUserNoticesRead(upToId: id)
                    }
                } else {
                    await HaoAPI.markNotificationsRead(type: selectedType)
                }
            }
        } catch let error as APIError {
            errorMessage = error.errorDescription
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadMore() async {
        guard hasMore, !isLoadingMore, !isLoading else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        await load(page: page + 1)
    }
}
