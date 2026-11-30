import Foundation

/// 全局共享状态：分类列表（getTypeAll 的 "1" 分类）。
@MainActor
final class AppState: ObservableObject {
    @Published private(set) var categories: [CategoryItem] = []
    @Published private(set) var categoriesError: String?

    private var didLoad = false

    func loadCategoriesIfNeeded() async {
        guard !didLoad else { return }
        didLoad = true
        do {
            let groups = try await HaoAPI.fetchCategories()
            categories = groups["1"] ?? []
            categoriesError = nil
        } catch {
            // 分类失败不拦列表：chips 只剩「全部」，列表照常能刷。
            categoriesError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            didLoad = false
        }
    }

    func retryCategories() async {
        await loadCategoriesIfNeeded()
    }

    /// 用 getTypeAll 的 id 查分类名，查不到返回 nil（调用方显示 typeId 短码）。
    func categoryName(for typeId: String?) -> String? {
        guard let typeId else { return nil }
        return categories.first { $0.id == typeId }?.typeName
    }
}
