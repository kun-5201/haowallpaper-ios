import Foundation

/// 本地收藏：爱心存在 UserDefaults，存整条 WallpaperItem（我的页直接出网格）。
@MainActor
final class FavoritesStore: ObservableObject {
    @Published private(set) var items: [WallpaperItem] = []

    private let storageKey = "hao.favorites.v1"

    init() {
        load()
    }

    func contains(_ item: WallpaperItem) -> Bool {
        items.contains { $0.wtId == item.wtId }
    }

    func toggle(_ item: WallpaperItem) {
        if let index = items.firstIndex(where: { $0.wtId == item.wtId }) {
            items.remove(at: index)
        } else {
            items.insert(item, at: 0)
        }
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
