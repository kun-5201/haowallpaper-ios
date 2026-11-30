import SwiftUI

/// 我的页：本地收藏网格、关于、声明、打开哲风壁纸官网。
struct ProfileView: View {
    @EnvironmentObject private var favorites: FavoritesStore

    @State private var showSite = false

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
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
                        infoRow(label: "版本", value: "1.0.0（build 1）")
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
            .navigationTitle("我的")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: WallpaperItem.self) { item in
                DetailView(item: item)
            }
            .sheet(isPresented: $showSite) {
                WebViewSheet(url: URL(string: "https://haowallpaper.com")!, title: "哲风壁纸官网")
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
