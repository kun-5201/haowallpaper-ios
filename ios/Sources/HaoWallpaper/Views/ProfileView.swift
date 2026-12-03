import SwiftUI

/// 我的页：登录、今日剩余下载次数、站方收藏、本地收藏、消息通知、
/// 任务中心、QQ 群、关于、声明、退出登录。
/// 带自己的 NavigationStack；没有官网入口。
struct ProfileView: View {
    @EnvironmentObject private var favorites: FavoritesStore
    @EnvironmentObject private var authStore: AuthStore
    @EnvironmentObject private var history: HistoryStore

    @State private var showLogin = false
    @State private var remainingDownloads: Int? = nil
    @State private var notifyCount: Int? = nil

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    // 登录区。
                    VStack(alignment: .leading, spacing: 12) {
                        Text("登录")
                            .font(.headline)
                        if authStore.isLoggedIn {
                            HStack(spacing: 12) {
                                if let avatarURL = croppingURL(authStore.userImg) {
                                    RemoteImageView(url: avatarURL)
                                        .frame(width: 44, height: 44)
                                        .clipShape(Circle())
                                } else {
                                    Image(systemName: "person.circle.fill")
                                        .resizable()
                                        .frame(width: 44, height: 44)
                                        .foregroundColor(.secondary)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(authStore.userName ?? "已登录")
                                        .font(.subheadline)
                                    Text("已登录 · 原图下载已开通")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                NavigationLink {
                                    EditProfileView()
                                } label: {
                                    Text("改资料")
                                        .font(.subheadline)
                                }
                                .buttonStyle(.bordered)
                            }
                        } else {
                            Text("站方只支持微信扫码登录。登录后每天可下载原图 10 次。")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                            Button {
                                showLogin = true
                            } label: {
                                Label("登录（微信扫码）", systemImage: "qrcode")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }

                    // 账号数据行。
                    VStack(alignment: .leading, spacing: 12) {
                        // 今日剩余下载次数：登录时才调接口拿数字；
                        // 拿不到（匿名 / 失败）就不显示这一行。
                        if let remainingDownloads {
                            HStack {
                                Text("今日剩余下载次数")
                                    .font(.subheadline)
                                Spacer()
                                Text("\(remainingDownloads) 次")
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                            }
                        }

                        rowLink(title: "站方收藏", subtitle: "与账号同步") {
                            ServerFavoritesView()
                        }
                        rowLink(
                            title: "本地收藏",
                            subtitle: "本机保存的收藏",
                            trailing: "\(favorites.items.count) 张"
                        ) {
                            LocalFavoritesView(columns: columns)
                        }

                        rowLink(
                            title: "浏览记录",
                            subtitle: "点进详情页的壁纸",
                            trailing: "\(history.items.count) 张"
                        ) {
                            HistoryView()
                        }

                        // 消息通知：登录时有未读数且大于 0 才显示红色角标；
                        // 失败或匿名不显示。点按进通知列表页。
                        NavigationLink {
                            NotificationsView()
                        } label: {
                            HStack {
                                Text("消息通知")
                                    .font(.subheadline)
                                Spacer()
                                if let notifyCount, notifyCount > 0 {
                                    Text("\(notifyCount)")
                                        .font(.caption)
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 2)
                                        .background(Color.red)
                                        .clipShape(Capsule())
                                }
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        rowLink(title: "我的投稿", subtitle: "审核中 / 已下架 / 已删除") {
                            MyPostsView()
                        }

                        rowLink(title: "任务中心") {
                            TaskCenterView()
                        }
                        rowLink(title: "兑换码", subtitle: "抖音抽奖等活动兑换") {
                            RedeemView()
                        }
                        rowLink(title: "打赏设置", subtitle: "开通后详情页显示打赏入口") {
                            RewardSettingsView()
                        }
                        rowLink(title: "设置") {
                            SettingsView()
                        }
                        rowLink(title: "QQ群", subtitle: "问题反馈") {
                            QQListView()
                        }
                    }

                    // 关于：只留版本行。
                    VStack(alignment: .leading, spacing: 8) {
                        Text("关于")
                            .font(.headline)
                        infoRow(label: "版本", value: "2.1.16")
                    }
                    .font(.subheadline)

                    // 声明。
                    VStack(alignment: .leading, spacing: 8) {
                        Text("声明")
                            .font(.headline)
                        Text("非官方第三方客户端，壁纸版权归原作者与哲风壁纸所有，仅供个人欣赏。App 内图片均来自 haowallpaper.com 在线加载，不打包进 App；原图下载需原站账号登录。")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }

                    // 退出登录：先调站方退出接口，再清本地登录态；
                    // 接口失败也不报错，直接清本地。
                    if authStore.isLoggedIn {
                        Button(role: .destructive) {
                            Task {
                                await HaoAPI.exitLogin()
                                authStore.logout()
                            }
                        } label: {
                            Text("退出登录")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding()
            }
            // iOS 26 悬浮 tab 栏会盖住底部内容，留出 88pt。
            .safeAreaInset(edge: .bottom) {
                Color.clear.frame(height: 88)
            }
            .navigationTitle("我的")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: WallpaperItem.self) { item in
                DetailView(item: item)
            }
            .sheet(isPresented: $showLogin) {
                WeChatLoginView()
            }
            .task(id: authStore.isLoggedIn) {
                await loadAccountRows()
            }
        }
    }

    /// 登录时进页面加载：今日剩余下载次数 + 消息未读数；
    /// 匿名或任一接口失败时只不显示对应行，不报错、不编数据。
    private func loadAccountRows() async {
        guard authStore.isLoggedIn else {
            remainingDownloads = nil
            notifyCount = nil
            return
        }
        do {
            remainingDownloads = try await HaoAPI.fetchDownCount(soType: 1, wtId: "")
        } catch {
            remainingDownloads = nil
        }
        do {
            notifyCount = try await HaoAPI.fetchNotifyCount()
        } catch {
            notifyCount = nil
        }
    }

    private func rowLink<Destination: View>(
        title: String,
        subtitle: String? = nil,
        trailing: String? = nil,
        @ViewBuilder destination: () -> Destination
    ) -> some View {
        NavigationLink(destination: destination()) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline)
                    if let subtitle {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                Spacer()
                if let trailing {
                    Text(trailing)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func infoRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .foregroundColor(.secondary)
                .frame(width: 72, alignment: .leading)
            Text(value)
        }
    }
}

/// 站方收藏页：isFavorites:true 的壁纸列表（与账号同步）。
/// 匿名点进会调 isFavorites:true 接口返回 305，
/// WallpaperListView 的错误态会显示中文错误，不再包登录判断。
/// 没有自己的 NavigationStack，靠祖先（ProfileView）的栈。
struct ServerFavoritesView: View {
    var body: some View {
        WallpaperListView(query: WallpaperQuery(
            kind: .wide,
            filter: WallpaperFilter(isFavorites: true)
        ))
        .navigationTitle("站方收藏")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// 本地收藏网格页：FavoritesStore.items 的 3 列网格，点卡片进详情页。
/// 没有自己的 NavigationStack，靠祖先（ProfileView）的栈解析
/// .navigationDestination(for: WallpaperItem.self)。
struct LocalFavoritesView: View {
    let columns: [GridItem]

    @EnvironmentObject private var favorites: FavoritesStore

    var body: some View {
        Group {
            if favorites.items.isEmpty {
                emptyView
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(favorites.items) { item in
                            NavigationLink(value: item) {
                                WallpaperCardView(item: item, kind: .tall)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding()
                }
                // iOS 26 悬浮 tab 栏会盖住底部内容，留出 88pt。
                .safeAreaInset(edge: .bottom) {
                    Color.clear.frame(height: 88)
                }
            }
        }
        .navigationTitle("本地收藏")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var emptyView: some View {
        VStack(spacing: 12) {
            Image(systemName: "heart")
                .font(.largeTitle)
                .foregroundColor(.secondary)
            Text("还没有收藏的壁纸，在详情页点爱心即可收藏。")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// QQ 群列表页：群名、状态、群号，每行一个「加群」外链（系统打开）。
/// 没有自己的 NavigationStack，靠祖先（ProfileView）的栈。
struct QQListView: View {
    @State private var groups: [QQGroup] = []
    @State private var isLoading = false
    @State private var errorMessage: String? = nil

    var body: some View {
        Group {
            if isLoading, groups.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage, groups.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.largeTitle)
                        .foregroundColor(.secondary)
                    Text(errorMessage)
                        .multilineTextAlignment(.center)
                        .foregroundColor(.secondary)
                        .padding(.horizontal)
                    Button("重试") {
                        Task { await load() }
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if groups.isEmpty {
                Text("暂无 QQ 群")
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(group.groupName ?? "QQ 群")
                                        .font(.subheadline)
                                    HStack(spacing: 12) {
                                        if let statusText = group.statusText, !statusText.isEmpty {
                                            Text(statusText)
                                                .font(.caption)
                                                .foregroundColor(.secondary)
                                        }
                                        if let groupNumber = group.groupNumber, !groupNumber.isEmpty {
                                            Text("群号：\(groupNumber)")
                                                .font(.caption)
                                                .foregroundColor(.secondary)
                                        }
                                    }
                                }
                                Spacer()
                                if let joinUrl = group.joinUrl,
                                   let url = URL(string: joinUrl) {
                                    Link("加群", destination: url)
                                        .buttonStyle(.bordered)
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
        .navigationTitle("QQ群")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await load()
        }
    }

    private func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        errorMessage = nil
        do {
            groups = try await HaoAPI.fetchQQList()
        } catch let error as APIError {
            errorMessage = error.errorDescription
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
