import SwiftUI

/// 列表页种类：宽屏 / 竖屏 / 动态。
enum ListKind {
    case wide
    case tall
    case dynamic

    var title: String {
        switch self {
        case .wide: return "宽屏壁纸"
        case .tall: return "竖屏壁纸"
        case .dynamic: return "动态壁纸"
        }
    }

    /// 列表接口 wpType：
    /// "1" 电脑静态、"2" 手机静态；动态 tab 的 "3,4,5,6" 与搜索的
    /// "1,2,3,4,5,6" 已于 2026-11-30 实测可用。
    var wpType: String {
        switch self {
        case .wide: return "1"
        case .tall: return "2"
        case .dynamic: return "3,4,5,6"
        }
    }

    var columns: [GridItem] {
        switch self {
        case .wide, .dynamic:
            return [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
        case .tall:
            return [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
        }
    }

    /// 卡片图比例：宽屏 / 动态固定 16:9；竖屏按壁纸自身 rw/rh。
    func cardAspectRatio(for item: WallpaperItem) -> CGFloat {
        switch self {
        case .wide, .dynamic:
            return 16.0 / 9.0
        case .tall:
            return item.aspectRatio ?? (9.0 / 16.0)
        }
    }
}

/// 列表里的一张壁纸卡片：缩略图、标签前两三个、分辨率、下载量。
struct WallpaperCardView: View {
    let item: WallpaperItem
    let kind: ListKind

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottomTrailing) {
                AsyncImage(url: item.thumbURL) { phase in
                    switch phase {
                    case .empty:
                        ZStack {
                            Color.gray.opacity(0.2)
                            ProgressView()
                        }
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    case .failure:
                        ZStack {
                            Color.gray.opacity(0.2)
                            Image(systemName: "photo")
                                .foregroundColor(.gray)
                        }
                    @unknown default:
                        Color.gray.opacity(0.2)
                    }
                }
                // .fit（不是 .fill）：.fill 会为凑满行高把图撑出列宽，
                // 真机上第一行两张卡就是这么重叠的；.fit 绝不超出列宽。
                .frame(maxWidth: .infinity)
                .aspectRatio(kind.cardAspectRatio(for: item), contentMode: .fit)
                .clipped()
                .cornerRadius(10)

                if item.isVideo {
                    Image(systemName: "play.circle.fill")
                        .font(.title3)
                        .foregroundColor(.white)
                        .shadow(radius: 3)
                        .padding(6)
                }
            }

            Text(item.title)
                .font(.caption)
                .lineLimit(1)

            HStack(spacing: 4) {
                if !item.resolutionText.isEmpty {
                    Text(item.resolutionText)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Image(systemName: "arrow.down.circle")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                Text(item.downCount ?? "0")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
    }
}
