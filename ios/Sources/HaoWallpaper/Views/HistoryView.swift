import SwiftUI

/// 浏览记录页：点进详情页的壁纸倒序排列，点卡片进详情页。
/// 没有自己的 NavigationStack，靠祖先（ProfileView）的栈解析
/// .navigationDestination(for: WallpaperItem.self)。
struct HistoryView: View {
    @EnvironmentObject private var history: HistoryStore

    @State private var showClearConfirm = false

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
    ]

    var body: some View {
        Group {
            if history.items.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "clock")
                        .font(.largeTitle)
                        .foregroundColor(.secondary)
                    Text("还没有浏览记录，点进一张壁纸就会记在这里。")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(history.items) { item in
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
        .navigationTitle("浏览记录")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !history.items.isEmpty {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("清空") {
                        showClearConfirm = true
                    }
                }
            }
        }
        .alert("清空浏览记录？", isPresented: $showClearConfirm) {
            Button("清空", role: .destructive) {
                history.clear()
            }
            Button("取消", role: .cancel) {}
        }
    }
}
