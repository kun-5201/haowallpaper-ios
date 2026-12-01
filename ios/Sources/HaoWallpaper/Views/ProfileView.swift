import SwiftUI

/// 我的页：登录、本地收藏网格、关于、声明、打开哲风壁纸官网。
struct ProfileView: View {
    @EnvironmentObject private var favorites: FavoritesStore
    @EnvironmentObject private var authStore: AuthStore

    @State private var showSite = false
    @State private var showLogin = false

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    // 登录：站方只支持微信扫码登录，没有手机号/密码入口。
                    // 打开原站网页点右上角登录、微信扫一扫，登录成功后 App
                    // 自动从网页 cookie 里读出登录状态。
                    VStack(alignment: .leading, spacing: 12) {
                        Text("登录")
                            .font(.headline)
                        if authStore.isLoggedIn {
                            HStack(spacing: 12) {
                                if let userImg = authStore.userImg,
                                   let avatarURL = URL(string: userImg) {
                                    AsyncImage(url: avatarURL) { phase in
                                        switch phase {
                                        case .success(let image):
                                            image.resizable().scaledToFill()
                                        default:
                                            Image(systemName: "person.circle.fill")
                                                .resizable()
                                                .foregroundColor(.secondary)
                                        }
                                    }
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
                                Button("退出登录") {
                                    WebView.clearLoginCookies()
                                    authStore.logout()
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

                    // 收藏
                    VStack(alignment: .leading, spacing: 12) {
                        Text("我的收藏")
                            .font(.headline)
                        if favorites.items.isEmpty {
                            Text("还没有收藏的壁纸，在详情页点爱心即可收藏。")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                        } else {
                            LazyVGrid(columns: columns, spacing: 10) {
                                ForEach(favorites.items) { item in
                                    NavigationLink(value: item) {
                                        WallpaperCardView(item: item, kind: .tall)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    // 关于
                    VStack(alignment: .leading, spacing: 8) {
                        Text("关于")
                            .font(.headline)
                        infoRow(label: "版本", value: "1.0.3（build 4）")
                        infoRow(label: "Commit", value: BuildInfo.shortCommit)
                        infoRow(label: "构建号", value: BuildInfo.build)
                        infoRow(label: "构建日期", value: BuildInfo.date)
                    }
                    .font(.subheadline)

                    // 声明
                    VStack(alignment: .leading, spacing: 8) {
                        Text("声明")
                            .font(.headline)
                        Text("非官方第三方客户端，壁纸版权归原作者与哲风壁纸所有，仅供个人欣赏。App 内图片均来自 haowallpaper.com 在线加载，不打包进 App；原图下载需原站账号登录。")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }

                    Button {
                        showSite = true
                    } label: {
                        Label("打开哲风壁纸官网", systemImage: "safari")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    Text("登录后可在站内按站方流程下载原图。")
                        .font(.caption)
                        .foregroundColor(.secondary)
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
            .sheet(isPresented: $showSite) {
                WebViewSheet(
                    url: URL(string: "https://haowallpaper.com")!,
                    title: "哲风壁纸官网",
                    onUserDataCookie: { value in
                        _ = authStore.applyUserDataCookie(value)
                    }
                )
            }
            .sheet(isPresented: $showLogin) {
                WeChatLoginView()
            }
        }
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
