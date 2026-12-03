import Foundation

/// 浏览记录：点进详情页的壁纸按时间倒序存本机，最多 100 条，
/// 同一张重复点只保留最新一次的位置。只存整条 WallpaperItem，
/// 跟本地收藏同一套 UserDefaults 存法，退出登录也不清。
@MainActor
final class HistoryStore: ObservableObject {
    @Published private(set) var items: [WallpaperItem] = []

    private let storageKey = "hao.history.v1"
    private let maxCount = 100

    init() {
        load()
    }

    func record(_ item: WallpaperItem) {
        guard !item.wtId.isEmpty else { return }
        items.removeAll { $0.wtId == item.wtId }
        items.insert(item, at: 0)
        if items.count > maxCount {
            items = Array(items.prefix(maxCount))
        }
        save()
    }

    func clear() {
        items = []
        save()
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([WallpaperItem].self, from: data)
        else { return }
        items = decoded
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(items) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }
}
