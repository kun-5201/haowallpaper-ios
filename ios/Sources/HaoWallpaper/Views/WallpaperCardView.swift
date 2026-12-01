import SwiftUI

/// 列表页种类：宽屏 / 竖屏 / 动态 / 头像。
enum ListKind: Hashable {
    case wide
    case tall
    case dynamic
    case avatar

    var title: String {
        switch self {
        case .wide: return "宽屏壁纸"
        case .tall: return "竖屏壁纸"
        case .dynamic: return "动态壁纸"
        case .avatar: return "头像"
        }
    }

    /// 列表接口 wpType：
    /// "1" 电脑静态、"2" 手机静态；动态 tab 的 "3,4,5,6" 与搜索的
    /// "1,2,3,4,5,6" 已于 2026-11-30 实测可用。
    /// 头像页跟原站 headImgView 一样用 wpType "1"。
    var wpType: String {
        switch self {
        case .wide: return "1"
        case .tall: return "2"
        case .dynamic: return "3,4,5,6"
        case .avatar: return "1"
        }
    }

    /// 默认排序：宽屏/竖屏/动态是最热（3）；头像页跟原站 headImgView
    /// 一样默认 sortType 4（2026-12-01 实测 sortType 4 + wpType "1" 返回 200）。
    var defaultSortType: Int {
        switch self {
        case .avatar: return 4
        default: return 3
        }
    }

    var columns: [GridItem] {
        switch self {
        case .wide, .dynamic:
            return [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
        case .tall, .avatar:
            return [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
        }
    }

    /// 卡片图比例：宽屏 / 动态固定 16:9；竖屏按壁纸自身 rw/rh；头像固定 1:1 方形。
    func cardAspectRatio(for item: WallpaperItem) -> CGFloat {
        switch self {
        case .wide, .dynamic:
            return 16.0 / 9.0
        case .tall:
            return item.aspectRatio ?? (9.0 / 16.0)
        case .avatar:
            return 1.0
        }
    }
}

/// 列表里的一张壁纸卡片：缩略图、标签前两三个、分辨率、下载量。
/// serverFavorited 为 true 时图片左上角叠红色爱心小徽标（服务端已收藏）。
struct WallpaperCardView: View {
    let item: WallpaperItem
    let kind: ListKind
    /// 服务端已收藏时为 true，左上角叠红色爱心徽标；默认 false，旧调用不用改。
    var serverFavorited: Bool = false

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

                if serverFavorited {
                    Image(systemName: "heart.fill")
                        .font(.caption)
                        .foregroundColor(.red)
                        .shadow(radius: 2)
                        .padding(6)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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
