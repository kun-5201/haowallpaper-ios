import Foundation

/// 全局共享状态：分类列表（getTypeAll 的 "1" 分类）。
@MainActor
final class AppState: ObservableObject {
    @Published private(set) var categories: [CategoryItem] = []
    @Published private(set) var categoriesError: String?
    @Published private(set) var facets: FacetData?
    @Published private(set) var facetsError: String?
    /// 旧色卡（getTypeAll "3"）。
    @Published private(set) var oldColors: [CategoryItem] = []
    /// K 数档（getTypeAll "2"）。
    @Published private(set) var kTiers: [CategoryItem] = []

    private var didLoad = false
    private var didLoadFacets = false

    /// 2026-11-30 实测的 getTypeAll "1" 分类（静态数据，解密验证过）：
    /// 线上拉取失败时兜底用，保证分类 chips 一直可用；
    /// 下次启动仍会重新拉取最新的。
    static let fallbackCategories: [CategoryItem] = [
        CategoryItem(id: "35c203f75643ac7803b8f706fa91ef40", typeName: "魅力｜迷人", typeCode: "魅力四溢"),
        CategoryItem(id: "ea0a4b100d440b83f2feec8abbd3d9e1", typeName: "自制｜艺术", typeCode: "自制/艺术"),
        CategoryItem(id: "760943d7b1ac898ff9eb31900cbf5df7", typeName: "安逸｜自由", typeCode: "安逸/自由"),
        CategoryItem(id: "55bcd42f60c4631af0a90bacec892958", typeName: "科幻｜星云", typeCode: "科幻/星云"),
        CategoryItem(id: "553dff627434cc5683a776216c6045d2", typeName: "动漫｜二次元", typeCode: "Anime"),
        CategoryItem(id: "0202b9e54c3e843a4e70dc0150399d11", typeName: "自然｜风景", typeCode: "风景"),
        CategoryItem(id: "15ea11c65ce0d00c1e4bf042a66dbe15", typeName: "游戏｜玩具", typeCode: "游戏/玩具"),
        CategoryItem(id: "25e2d674a895d54b467a9e4820a12e04", typeName: "程序｜代码", typeCode: "程序"),
        CategoryItem(id: "ef9afbc2abbafdb6c414df491842c735", typeName: "未定义", typeCode: "General"),
    ]

    func loadCategoriesIfNeeded() async {
        guard !didLoad else { return }
        didLoad = true
        // 失败重试 3 次（每次间隔 1 秒）：真机上分类和列表同时发请求，
        // 偶发一次失败不应直接报红；3 次都失败再用静态分类兜底。
        var lastError: Error?
        for attempt in 1...3 {
            do {
                let groups = try await HaoAPI.fetchCategories()
                categories = groups["1"] ?? []
                categoriesError = nil
                return
            } catch {
                lastError = error
                if attempt < 3 {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                }
            }
        }
        // 3 次都失败：用已验证的静态分类兜底，列表和筛选照常用，
        // 下次启动仍会重新拉取最新分类。
        categories = Self.fallbackCategories
        categoriesError = nil
        _ = lastError
    }

    func retryCategories() async {
        didLoad = false
        await loadCategoriesIfNeeded()
    }

    /// 用 getTypeAll 的 id 查分类名，查不到返回 nil（调用方显示 typeId 短码）。
    func categoryName(for typeId: String?) -> String? {
        guard let typeId else { return nil }
        return categories.first { $0.id == typeId }?.typeName
    }

    /// 拉取 v2.0 facet 筛选 + 旧色卡 / K 数档。
    /// fetchFacetAll 存 facets；fetchCategories 取 "3" 存 oldColors、"2" 存 kTiers。
    /// 失败不崩、保留旧值（facets 失败时记 facetsError，oldColors/kTiers 保持原样）。
    func loadFacetsIfNeeded() async {
        guard !didLoadFacets else { return }
        didLoadFacets = true
        do {
            facets = try await HaoAPI.fetchFacetAll()
            facetsError = nil
        } catch {
            facetsError = error.localizedDescription
        }
        do {
            let groups = try await HaoAPI.fetchCategories()
            if let colors = groups["3"] { oldColors = colors }
            if let tiers = groups["2"] { kTiers = tiers }
        } catch {
            // 保留旧值。
        }
    }

    /// 用 getTypeAll "3" 的 id 查旧色卡名，查不到返回 nil。
    func oldColorName(for colorId: String?) -> String? {
        guard let colorId else { return nil }
        return oldColors.first { $0.id == colorId }?.typeName
    }
}
