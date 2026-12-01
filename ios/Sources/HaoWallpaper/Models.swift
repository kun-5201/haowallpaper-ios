import Foundation

/// 站方字段偶尔是字符串、偶尔是数字，解码时宽容处理。
enum LenientDecode {
    static func string<K: CodingKey>(_ container: KeyedDecodingContainer<K>, forKey key: K) -> String? {
        if let value = try? container.decode(String.self, forKey: key) { return value }
        if let value = try? container.decode(Int.self, forKey: key) { return String(value) }
        if let value = try? container.decode(Double.self, forKey: key) { return String(value) }
        return nil
    }

    static func int<K: CodingKey>(_ container: KeyedDecodingContainer<K>, forKey key: K) -> Int? {
        if let value = try? container.decode(Int.self, forKey: key) { return value }
        if let value = try? container.decode(String.self, forKey: key) { return Int(value) }
        return nil
    }

    static func bool<K: CodingKey>(_ container: KeyedDecodingContainer<K>, forKey key: K) -> Bool? {
        if let value = try? container.decode(Bool.self, forKey: key) { return value }
        if let value = try? container.decode(Int.self, forKey: key) { return value != 0 }
        if let value = try? container.decode(String.self, forKey: key) {
            switch value.lowercased() {
            case "true", "1": return true
            case "false", "0": return false
            default: return nil
            }
        }
        return nil
    }
}

/// 壁纸列表项（实测原样字段）。
struct WallpaperItem: Identifiable, Codable, Hashable {
    /// 壁纸 id，详情路由用它。
    let wtId: String
    /// 1 电脑静态、2 手机静态、3/4 电脑动态、5/6 手机动态。
    let type: Int
    let userId: String?
    /// 取图接口用它（本 App 只用 path 直链，不调取图接口）。
    let fileId: String?
    /// 如 "8.32 MB"。
    let fileMb: String?
    let typeId: String?
    let colorId: String?
    /// 宽，如 "6912"。
    let rw: String?
    /// 高。
    let rh: String?
    /// 如 "2026-10-21 13:53:09"。
    let createTime: String?
    /// 标签；列表里没有单独的标题字段，标题就用 labelList 拼。
    let labelList: [String]
    /// 字符串数字。
    let downCount: String?
    let favorCount: String?
    /// 如 "/cache_file/2026_10_21_file/19886917858972544.png"。
    let thumbPath: String?
    /// 如 "/pre_cache_file/2026_10_21_file/19886917858972544.png"，
    /// 动态壁纸时是 .mp4。
    let previewPath: String?
    /// 仅动态壁纸有，如 "/video_reduce_file/2026_11_22_file/20064847678952512.mp4"。
    let videoPath: String?
    /// 小缩略图 webp 列表，可不用。
    let thumbTiers: [String]?

    var id: String { wtId }

    enum CodingKeys: String, CodingKey {
        case wtId, type, userId, fileId, fileMb, typeId, colorId, rw, rh
        case createTime, labelList, downCount, favorCount
        case thumbPath, previewPath, videoPath, thumbTiers
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        wtId = LenientDecode.string(container, forKey: .wtId) ?? ""
        type = LenientDecode.int(container, forKey: .type) ?? 0
        userId = LenientDecode.string(container, forKey: .userId)
        fileId = LenientDecode.string(container, forKey: .fileId)
        fileMb = LenientDecode.string(container, forKey: .fileMb)
        typeId = LenientDecode.string(container, forKey: .typeId)
        colorId = LenientDecode.string(container, forKey: .colorId)
        rw = LenientDecode.string(container, forKey: .rw)
        rh = LenientDecode.string(container, forKey: .rh)
        createTime = LenientDecode.string(container, forKey: .createTime)
        labelList = (try? container.decode([String].self, forKey: .labelList)) ?? []
        downCount = LenientDecode.string(container, forKey: .downCount)
        favorCount = LenientDecode.string(container, forKey: .favorCount)
        thumbPath = LenientDecode.string(container, forKey: .thumbPath)
        previewPath = LenientDecode.string(container, forKey: .previewPath)
        videoPath = LenientDecode.string(container, forKey: .videoPath)
        thumbTiers = try? container.decode([String].self, forKey: .thumbTiers)
    }

    /// 动态壁纸：type 3~6，或带 videoPath。
    var isVideo: Bool { type >= 3 || videoPath != nil }

    /// 宽屏（电脑）：type 1 / 3 / 4；竖屏（手机）：type 2 / 5 / 6。
    var isWide: Bool { type == 1 || type == 3 || type == 4 }

    var title: String {
        labelList.isEmpty ? "无标题壁纸" : labelList.joined(separator: " · ")
    }

    var shortLabels: [String] { Array(labelList.prefix(3)) }

    var resolutionText: String {
        guard let rw, let rh, !rw.isEmpty, !rh.isEmpty else { return "" }
        return "\(rw)×\(rh)"
    }

    var aspectRatio: CGFloat? {
        guard let rw, let rh,
              let width = Double(rw), let height = Double(rh),
              width > 0, height > 0
        else { return nil }
        return CGFloat(width / height)
    }

    var thumbURL: URL? {
        guard let thumbPath else { return nil }
        return URL(string: HaoAPI.cdnBase + thumbPath)
    }

    var previewURL: URL? {
        guard let previewPath else { return nil }
        return URL(string: HaoAPI.cdnBase + previewPath)
    }

    var videoURL: URL? {
        guard let videoPath else { return nil }
        return URL(string: HaoAPI.cdnBase + videoPath)
    }

    /// 原站详情路由：宽屏 homeViewLook，竖屏 mobileViewLook。
    var detailURL: URL {
        let route = isWide ? "homeViewLook" : "mobileViewLook"
        return URL(string: "\(HaoAPI.siteBase)/\(route)/\(wtId)")!
    }
}

/// 分类 / K 数档 / 颜色（getTypeAll 返回的条目）。
struct CategoryItem: Identifiable, Codable, Hashable {
    let id: String
    let typeName: String
    let typeCode: String?

    init(id: String, typeName: String, typeCode: String? = nil) {
        self.id = id
        self.typeName = typeName
        self.typeCode = typeCode
    }

    enum CodingKeys: String, CodingKey {
        case id, typeName, typeCode
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = LenientDecode.string(container, forKey: .id) ?? ""
        typeName = LenientDecode.string(container, forKey: .typeName) ?? ""
        typeCode = LenientDecode.string(container, forKey: .typeCode)
    }
}

/// 列表接口解密后的 JSON：{capped, list, pages, total}。
struct WallpaperListResult: Decodable {
    var capped: Bool?
    var list: [WallpaperItem] = []
    var pages: Int?
    var total: Int?
}

/// 加密接口的外层响应：{"status":200,"msg":"成功","type":null,"data":"<Base64 密文>"}。
struct EncryptedEnvelope: Decodable {
    let status: Int
    let msg: String?
    let data: String?
}

/// 搜索联想（明文）接口的外层响应：data 是字符串数组。
struct SuggestionEnvelope: Decodable {
    let status: Int
    let msg: String?
    let data: [String]?
}

/// 登录成功后的用户信息（站方 userData cookie / stateLogin 返回的 JSON：
/// {code, userName, userImg, userBrief, token}）。
struct LoginUserData: Decodable {
    var code: String?
    var userName: String?
    var userImg: String?
    var userBrief: String?
    var token: String?

    enum CodingKeys: String, CodingKey {
        case code, userName, userImg, userBrief, token
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        code = LenientDecode.string(container, forKey: .code)
        userName = LenientDecode.string(container, forKey: .userName)
        userImg = LenientDecode.string(container, forKey: .userImg)
        userBrief = LenientDecode.string(container, forKey: .userBrief)
        token = LenientDecode.string(container, forKey: .token)
    }

    init(code: String?, userName: String?, userImg: String?, userBrief: String?, token: String?) {
        self.code = code
        self.userName = userName
        self.userImg = userImg
        self.userBrief = userBrief
        self.token = token
    }
}

// MARK: - v2.0 新增（2026-12-01 实测；全部字段可选 / lenient，解码失败不崩）

/// getFacetAll 的一条筛选项：分类 / 颜色 / 版式 / 心情共用。
/// 颜色多 swatch（色板），版式多 group（分组）。
/// Identifiable：DiscoverView 里 ForEach 直接遍历 facets 数组（id 就是站方 id）。
struct FacetItem: Decodable, Hashable, Identifiable {
    let id: String
    let name: String
    let enName: String?
    let hint: String?
    let scope: String?
    let group: String?
    let swatch: String?

    enum CodingKeys: String, CodingKey {
        case id, name, enName, hint, scope, group, swatch
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = LenientDecode.string(container, forKey: .id) ?? ""
        name = LenientDecode.string(container, forKey: .name) ?? ""
        enName = LenientDecode.string(container, forKey: .enName)
        hint = LenientDecode.string(container, forKey: .hint)
        scope = LenientDecode.string(container, forKey: .scope)
        group = LenientDecode.string(container, forKey: .group)
        swatch = LenientDecode.string(container, forKey: .swatch)
    }
}

/// getFacetAll 解密后：{category:[17], color:[14], layout:[15], mood:[9], lumaDark:30, lumaLight:65}。
struct FacetData: Decodable {
    var category: [FacetItem] = []
    var color: [FacetItem] = []
    var layout: [FacetItem] = []
    var mood: [FacetItem] = []
    var lumaDark: Int?
    var lumaLight: Int?

    enum CodingKeys: String, CodingKey {
        case category, color, layout, mood, lumaDark, lumaLight
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        category = (try? container.decode([FacetItem].self, forKey: .category)) ?? []
        color = (try? container.decode([FacetItem].self, forKey: .color)) ?? []
        layout = (try? container.decode([FacetItem].self, forKey: .layout)) ?? []
        mood = (try? container.decode([FacetItem].self, forKey: .mood)) ?? []
        lumaDark = LenientDecode.int(container, forKey: .lumaDark)
        lumaLight = LenientDecode.int(container, forKey: .lumaLight)
    }
}

/// 壁纸列表筛选条件（v2.0 facet 筛选 + 旧 typeId/colorId/lbName）。
struct WallpaperFilter: Hashable {
    var typeId: String? = nil
    var colorId: String? = nil
    var category: String? = nil
    var color: String? = nil
    var mood: String? = nil
    var layout: String? = nil
    var lbName: String? = nil
    var isFavorites: Bool = false
}

/// 壁纸列表查询：种类 + 排序 + 筛选 + 可选标题覆盖。
/// ListKind 在 WallpaperCardView.swift 里定义，这里不重复定义。
struct WallpaperQuery: Hashable {
    var kind: ListKind
    var sortType: Int
    var filter: WallpaperFilter = WallpaperFilter()
    var titleOverride: String? = nil

    init(kind: ListKind, sortType: Int? = nil, filter: WallpaperFilter = WallpaperFilter(), titleOverride: String? = nil) {
        self.kind = kind
        self.sortType = sortType ?? kind.defaultSortType
        self.filter = filter
        self.titleOverride = titleOverride
    }

    static func == (lhs: WallpaperQuery, rhs: WallpaperQuery) -> Bool {
        lhs.kind == rhs.kind
            && lhs.sortType == rhs.sortType
            && lhs.filter == rhs.filter
            && lhs.titleOverride == rhs.titleOverride
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(kind)
        hasher.combine(sortType)
        hasher.combine(filter)
        hasher.combine(titleOverride)
    }
}

/// 排序档：1–9（9=去年热榜，2026-12-01 实测 sortType 1–9 都有效）。
enum WallpaperSort {
    static let all: [(value: Int, label: String)] = [
        (1, "最新"), (2, "推荐"), (3, "昨日热门"), (4, "近三天热门"),
        (5, "上周热门"), (6, "上月热门"), (7, "近3月热门"),
        (8, "近半年热门"), (9, "去年热榜"),
    ]
}

/// 社区首页热门帖标题：{postsTitle, ptCodeId}。
struct ForumHotTitle: Decodable {
    var postsTitle: String?
    var ptCodeId: String?

    enum CodingKeys: String, CodingKey {
        case postsTitle, ptCodeId
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        postsTitle = LenientDecode.string(container, forKey: .postsTitle)
        ptCodeId = LenientDecode.string(container, forKey: .ptCodeId)
    }
}

/// 社区首页作者榜 / 帖子榜共用：{key, name, mainLabel?, subLabel?, items}。
struct ForumBoardGroup: Decodable {
    var key: String?
    var name: String?
    var mainLabel: String?
    var subLabel: String?
    var items: [ForumBoardItem] = []

    enum CodingKeys: String, CodingKey {
        case key, name, mainLabel, subLabel, items
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        key = LenientDecode.string(container, forKey: .key)
        name = LenientDecode.string(container, forKey: .name)
        mainLabel = LenientDecode.string(container, forKey: .mainLabel)
        subLabel = LenientDecode.string(container, forKey: .subLabel)
        items = (try? container.decode([ForumBoardItem].self, forKey: .items)) ?? []
    }
}

/// 榜单里的一项（作者榜 / 帖子榜两种形状的可选字段并集）。
/// 作者榜 item 带 fans/img/thumbs，帖子榜 item 带 cover/favorites/likes。
struct ForumBoardItem: Decodable, Hashable {
    var id: String?
    var title: String?
    var img: String?
    var cover: String?
    var fans: Int?
    var main: Int?
    var sub: Int?
    var thumbs: [String]?
    var favorites: Int?
    var likes: Int?

    enum CodingKeys: String, CodingKey {
        case id, title, img, cover, fans, main, sub, thumbs, favorites, likes
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = LenientDecode.string(container, forKey: .id)
        title = LenientDecode.string(container, forKey: .title)
        img = LenientDecode.string(container, forKey: .img)
        cover = LenientDecode.string(container, forKey: .cover)
        fans = LenientDecode.int(container, forKey: .fans)
        main = LenientDecode.int(container, forKey: .main)
        sub = LenientDecode.int(container, forKey: .sub)
        if let values = try? container.decode([String].self, forKey: .thumbs) {
            thumbs = values
        } else if let values = try? container.decode([Int].self, forKey: .thumbs) {
            thumbs = values.map(String.init)
        } else {
            thumbs = nil
        }
        favorites = LenientDecode.int(container, forKey: .favorites)
        likes = LenientDecode.int(container, forKey: .likes)
    }
}

/// 社区首页 boardMeta：{defaultAuthorBoard, defaultPostBoard}。
struct ForumBoardMeta: Decodable {
    var defaultAuthorBoard: String?
    var defaultPostBoard: String?

    enum CodingKeys: String, CodingKey {
        case defaultAuthorBoard, defaultPostBoard
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        defaultAuthorBoard = LenientDecode.string(container, forKey: .defaultAuthorBoard)
        defaultPostBoard = LenientDecode.string(container, forKey: .defaultPostBoard)
    }
}

/// 社区首页分享用户：{ptCount, totalWallpapers, uftCount, uid, userImg, userName}。
struct ForumShareUser: Decodable {
    var ptCount: String?
    var totalWallpapers: String?
    var uftCount: String?
    var uid: String?
    var userImg: String?
    var userName: String?

    enum CodingKeys: String, CodingKey {
        case ptCount, totalWallpapers, uftCount, uid, userImg, userName
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        ptCount = LenientDecode.string(container, forKey: .ptCount)
        totalWallpapers = LenientDecode.string(container, forKey: .totalWallpapers)
        uftCount = LenientDecode.string(container, forKey: .uftCount)
        uid = LenientDecode.string(container, forKey: .uid)
        userImg = LenientDecode.string(container, forKey: .userImg)
        userName = LenientDecode.string(container, forKey: .userName)
    }
}

/// 社区首页壁纸标签：labelList 里的 {id, labelName}。
struct ForumLabel: Decodable {
    var id: String?
    var labelName: String?

    enum CodingKeys: String, CodingKey {
        case id, labelName
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = LenientDecode.string(container, forKey: .id)
        labelName = LenientDecode.string(container, forKey: .labelName)
    }
}

/// 社区首页壁纸：{fileId, labelList, type, wtId}。
/// 这里的 labelList 是 [{id, labelName}]，与 WallpaperItem 的 [String] 不同，单独建模。
struct ForumWallpaperItem: Decodable {
    var wtId: String?
    var fileId: String?
    var type: Int?
    var labels: [String] = []

    enum CodingKeys: String, CodingKey {
        case wtId, fileId, type, labelList
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        wtId = LenientDecode.string(container, forKey: .wtId)
        fileId = LenientDecode.string(container, forKey: .fileId)
        type = LenientDecode.int(container, forKey: .type)
        if let strings = try? container.decode([String].self, forKey: .labelList) {
            labels = strings
        } else if let objects = try? container.decode([ForumLabel].self, forKey: .labelList) {
            labels = objects.compactMap { $0.labelName }
        } else {
            labels = []
        }
    }
}

/// 社区首页（getWallpaperForumData 解密后）。
/// userData 实测是空对象 {}，形状不明，不建模。
struct ForumHome: Decodable {
    var posts: [ForumHotTitle] = []
    var authorBoards: [ForumBoardGroup] = []
    var postBoards: [ForumBoardGroup] = []
    var boardMeta: ForumBoardMeta?
    var shareUsers: [ForumShareUser] = []
    var wallpapers: [ForumWallpaperItem] = []
    var rewardEnabled: Bool?

    enum CodingKeys: String, CodingKey {
        case posts, authorBoards, postBoards, boardMeta, shareUsers, wallpapers, rewardEnabled
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        posts = (try? container.decode([ForumHotTitle].self, forKey: .posts)) ?? []
        authorBoards = (try? container.decode([ForumBoardGroup].self, forKey: .authorBoards)) ?? []
        postBoards = (try? container.decode([ForumBoardGroup].self, forKey: .postBoards)) ?? []
        boardMeta = try? container.decode(ForumBoardMeta.self, forKey: .boardMeta)
        shareUsers = (try? container.decode([ForumShareUser].self, forKey: .shareUsers)) ?? []
        wallpapers = (try? container.decode([ForumWallpaperItem].self, forKey: .wallpapers)) ?? []
        rewardEnabled = LenientDecode.bool(container, forKey: .rewardEnabled)
    }
}

/// 板块封面档位：{path, side, maxNeed}。
struct CoverTier: Decodable {
    var path: String?
    var side: String?
    var maxNeed: Int?

    enum CodingKeys: String, CodingKey {
        case path, side, maxNeed
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        path = LenientDecode.string(container, forKey: .path)
        side = LenientDecode.string(container, forKey: .side)
        maxNeed = LenientDecode.int(container, forKey: .maxNeed)
    }
}

/// 板块（forumBoard/list 的 categories 项，也是 forumBoard/detail 的返回体）。
struct ForumBoard: Decodable {
    var id: Int?
    var slug: String?
    var kind: String?
    var name: String?
    var subtitle: String?
    var coverFileId: String?
    var coverTiers: [CoverTier] = []
    var posts: Int?
    var todayNew: Int?
    var followers: Int?
    var intro: String?
    var indexable: Bool?
    var childCount: Int?
    var children: [ForumBoardChild] = []

    enum CodingKeys: String, CodingKey {
        case id, slug, kind, name, subtitle, coverFileId, coverTiers
        case posts, todayNew, followers, intro, indexable, childCount, children
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = LenientDecode.int(container, forKey: .id)
        slug = LenientDecode.string(container, forKey: .slug)
        kind = LenientDecode.string(container, forKey: .kind)
        name = LenientDecode.string(container, forKey: .name)
        subtitle = LenientDecode.string(container, forKey: .subtitle)
        coverFileId = LenientDecode.string(container, forKey: .coverFileId)
        coverTiers = (try? container.decode([CoverTier].self, forKey: .coverTiers)) ?? []
        posts = LenientDecode.int(container, forKey: .posts)
        todayNew = LenientDecode.int(container, forKey: .todayNew)
        followers = LenientDecode.int(container, forKey: .followers)
        intro = LenientDecode.string(container, forKey: .intro)
        indexable = LenientDecode.bool(container, forKey: .indexable)
        childCount = LenientDecode.int(container, forKey: .childCount)
        children = (try? container.decode([ForumBoardChild].self, forKey: .children)) ?? []
    }
}

/// 板块的子板块。
struct ForumBoardChild: Decodable {
    var id: Int?
    var slug: String?
    var kind: String?
    var name: String?
    var subtitle: String?
    var coverFileId: String?
    var coverTiers: [CoverTier] = []
    var workType: String?
    var posts: Int?
    var todayNew: Int?

    enum CodingKeys: String, CodingKey {
        case id, slug, kind, name, subtitle, coverFileId, coverTiers
        case workType, posts, todayNew
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = LenientDecode.int(container, forKey: .id)
        slug = LenientDecode.string(container, forKey: .slug)
        kind = LenientDecode.string(container, forKey: .kind)
        name = LenientDecode.string(container, forKey: .name)
        subtitle = LenientDecode.string(container, forKey: .subtitle)
        coverFileId = LenientDecode.string(container, forKey: .coverFileId)
        coverTiers = (try? container.decode([CoverTier].self, forKey: .coverTiers)) ?? []
        workType = LenientDecode.string(container, forKey: .workType)
        posts = LenientDecode.int(container, forKey: .posts)
        todayNew = LenientDecode.int(container, forKey: .todayNew)
    }
}

/// 板块列表（forumBoard/list 解密后）：{categories: [...]}。
struct ForumBoardList: Decodable {
    var categories: [ForumBoard] = []

    enum CodingKeys: String, CodingKey {
        case categories
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        categories = (try? container.decode([ForumBoard].self, forKey: .categories)) ?? []
    }
}

/// 帖子详情（getPostsDetails 解密后）。
/// repUserPostsDataDTO / repUserTopWapDTO 形状未实测，不建模。
struct PostDetailResponse: Decodable {
    var postsDTO: PostDTO?

    enum CodingKeys: String, CodingKey {
        case postsDTO
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        postsDTO = try? container.decode(PostDTO.self, forKey: .postsDTO)
    }
}

/// 帖子详情里的 postsDTO：{commentList, postsData, ptId, userData}。
struct PostDTO: Decodable {
    var commentList: [PostComment] = []
    var postsData: PostData?
    var ptId: Int?
    var userData: PostAuthor?

    enum CodingKeys: String, CodingKey {
        case commentList, postsData, ptId, userData
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        commentList = (try? container.decode([PostComment].self, forKey: .commentList)) ?? []
        postsData = try? container.decode(PostData.self, forKey: .postsData)
        ptId = LenientDecode.int(container, forKey: .ptId)
        userData = try? container.decode(PostAuthor.self, forKey: .userData)
    }
}

/// 帖子 AI 信息：{aiIntro, keywords}。
struct PostAI: Decodable {
    var aiIntro: String?
    var keywords: [String] = []

    enum CodingKeys: String, CodingKey {
        case aiIntro, keywords
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        aiIntro = LenientDecode.string(container, forKey: .aiIntro)
        keywords = (try? container.decode([String].self, forKey: .keywords)) ?? []
    }
}

/// 帖子主体数据。helpImgData 形状未实测，不建模。
struct PostData: Decodable {
    var ai: PostAI?
    var boardCategory: String?
    var boards: [PostBoardRef] = []
    var commentCount: Int?
    var createTime: String?
    var downloads: Int?
    var downloads7d: Int?
    var imgData: [PostImage] = []
    var isFavor: Bool?
    var isFollow: Bool?
    var isLike: Bool?
    var lookCount: Int?
    var pin: Bool?
    var postContent: String?
    var postsFavorCount: Int?
    var postsLikeCount: Int?
    var postsSeoTitle: String?
    var postsTitle: String?
    var postsType: Int?

    enum CodingKeys: String, CodingKey {
        case ai, boardCategory, boards, commentCount, createTime, downloads, downloads7d
        case imgData, isFavor, isFollow, isLike, lookCount, pin, postContent
        case postsFavorCount, postsLikeCount, postsSeoTitle, postsTitle, postsType
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        ai = try? container.decode(PostAI.self, forKey: .ai)
        boardCategory = LenientDecode.string(container, forKey: .boardCategory)
        boards = (try? container.decode([PostBoardRef].self, forKey: .boards)) ?? []
        commentCount = LenientDecode.int(container, forKey: .commentCount)
        createTime = LenientDecode.string(container, forKey: .createTime)
        downloads = LenientDecode.int(container, forKey: .downloads)
        downloads7d = LenientDecode.int(container, forKey: .downloads7d)
        imgData = (try? container.decode([PostImage].self, forKey: .imgData)) ?? []
        isFavor = LenientDecode.bool(container, forKey: .isFavor)
        isFollow = LenientDecode.bool(container, forKey: .isFollow)
        isLike = LenientDecode.bool(container, forKey: .isLike)
        lookCount = LenientDecode.int(container, forKey: .lookCount)
        pin = LenientDecode.bool(container, forKey: .pin)
        postContent = LenientDecode.string(container, forKey: .postContent)
        postsFavorCount = LenientDecode.int(container, forKey: .postsFavorCount)
        postsLikeCount = LenientDecode.int(container, forKey: .postsLikeCount)
        postsSeoTitle = LenientDecode.string(container, forKey: .postsSeoTitle)
        postsTitle = LenientDecode.string(container, forKey: .postsTitle)
        postsType = LenientDecode.int(container, forKey: .postsType)
    }
}

/// 帖子所属板块：{slug, name, kind, coverFileId, coverTiers, main}。
struct PostBoardRef: Decodable {
    var slug: String?
    var name: String?
    var kind: String?
    var coverFileId: String?
    var coverTiers: [CoverTier] = []
    var main: Int?

    enum CodingKeys: String, CodingKey {
        case slug, name, kind, coverFileId, coverTiers, main
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        slug = LenientDecode.string(container, forKey: .slug)
        name = LenientDecode.string(container, forKey: .name)
        kind = LenientDecode.string(container, forKey: .kind)
        coverFileId = LenientDecode.string(container, forKey: .coverFileId)
        coverTiers = (try? container.decode([CoverTier].self, forKey: .coverTiers)) ?? []
        main = LenientDecode.int(container, forKey: .main)
    }
}

/// 帖子图片：{id, type, fileId, desc, facets}。facets 形状未完全实测，只按 [String] 解。
struct PostImage: Decodable {
    var id: String?
    var type: Int?
    var fileId: String?
    var desc: String?
    var facets: [String]?

    enum CodingKeys: String, CodingKey {
        case id, type, fileId, desc, facets
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = LenientDecode.string(container, forKey: .id)
        type = LenientDecode.int(container, forKey: .type)
        fileId = LenientDecode.string(container, forKey: .fileId)
        desc = LenientDecode.string(container, forKey: .desc)
        facets = try? container.decode([String].self, forKey: .facets)
    }
}

/// 帖子作者：{postsUserId, userBrief, userImg, userName}。
struct PostAuthor: Decodable {
    var postsUserId: String?
    var userBrief: String?
    var userImg: String?
    var userName: String?

    enum CodingKeys: String, CodingKey {
        case postsUserId, userBrief, userImg, userName
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        postsUserId = LenientDecode.string(container, forKey: .postsUserId)
        userBrief = LenientDecode.string(container, forKey: .userBrief)
        userImg = LenientDecode.string(container, forKey: .userImg)
        userName = LenientDecode.string(container, forKey: .userName)
    }
}

/// 帖子评论（getPostsCommentList 的一项）。
struct PostComment: Decodable {
    var answerCount: Int?
    var content: String?
    var createTime: String?
    var foldedCount: Int?
    var foldedReplyCount: Int?
    var isLike: Bool?
    var likeCount: Int?
    var pctId: String?
    var state: Int?
    var uid: String?
    var userImg: String?
    var userName: String?

    enum CodingKeys: String, CodingKey {
        case answerCount, content, createTime, foldedCount, foldedReplyCount
        case isLike, likeCount, pctId, state, uid, userImg, userName
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        answerCount = LenientDecode.int(container, forKey: .answerCount)
        content = LenientDecode.string(container, forKey: .content)
        createTime = LenientDecode.string(container, forKey: .createTime)
        foldedCount = LenientDecode.int(container, forKey: .foldedCount)
        foldedReplyCount = LenientDecode.int(container, forKey: .foldedReplyCount)
        isLike = LenientDecode.bool(container, forKey: .isLike)
        likeCount = LenientDecode.int(container, forKey: .likeCount)
        pctId = LenientDecode.string(container, forKey: .pctId)
        state = LenientDecode.int(container, forKey: .state)
        uid = LenientDecode.string(container, forKey: .uid)
        userImg = LenientDecode.string(container, forKey: .userImg)
        userName = LenientDecode.string(container, forKey: .userName)
    }
}

/// 壁纸评论（comment/list 的 items 一项）。
struct WallpaperComment: Decodable {
    var id: String?
    var state: Int?
    var uid: String?
    var userName: String?
    var userImg: String?
    var content: String?
    var likeCount: Int?
    var replyCount: Int?
    var pinned: Bool?
    var foldedCount: Int?
    var foldedReplyCount: Int?
    var createTime: String?
    var replies: [WallpaperReply] = []

    enum CodingKeys: String, CodingKey {
        case id, state, uid, userName, userImg, content, likeCount, replyCount
        case pinned, foldedCount, foldedReplyCount, createTime, replies
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = LenientDecode.string(container, forKey: .id)
        state = LenientDecode.int(container, forKey: .state)
        uid = LenientDecode.string(container, forKey: .uid)
        userName = LenientDecode.string(container, forKey: .userName)
        userImg = LenientDecode.string(container, forKey: .userImg)
        content = LenientDecode.string(container, forKey: .content)
        likeCount = LenientDecode.int(container, forKey: .likeCount)
        replyCount = LenientDecode.int(container, forKey: .replyCount)
        pinned = LenientDecode.bool(container, forKey: .pinned)
        foldedCount = LenientDecode.int(container, forKey: .foldedCount)
        foldedReplyCount = LenientDecode.int(container, forKey: .foldedReplyCount)
        createTime = LenientDecode.string(container, forKey: .createTime)
        replies = (try? container.decode([WallpaperReply].self, forKey: .replies)) ?? []
    }
}

/// 壁纸评论的回复。
struct WallpaperReply: Decodable {
    var id: String?
    var rootId: String?
    var uid: String?
    var userName: String?
    var userImg: String?
    var content: String?
    var likeCount: Int?
    var createTime: String?

    enum CodingKeys: String, CodingKey {
        case id, rootId, uid, userName, userImg, content, likeCount, createTime
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = LenientDecode.string(container, forKey: .id)
        rootId = LenientDecode.string(container, forKey: .rootId)
        uid = LenientDecode.string(container, forKey: .uid)
        userName = LenientDecode.string(container, forKey: .userName)
        userImg = LenientDecode.string(container, forKey: .userImg)
        content = LenientDecode.string(container, forKey: .content)
        likeCount = LenientDecode.int(container, forKey: .likeCount)
        createTime = LenientDecode.string(container, forKey: .createTime)
    }
}

/// 壁纸评论列表（comment/list 解密后）。
/// participants 形状未实测（数量或用户列表不明），不建模。
struct WallpaperCommentListResult: Decodable {
    var wtId: String?
    var total: Int?
    var uploaderId: String?
    var items: [WallpaperComment] = []
    var nextCursor: String?

    enum CodingKeys: String, CodingKey {
        case wtId, total, uploaderId, items, nextCursor
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        wtId = LenientDecode.string(container, forKey: .wtId)
        total = LenientDecode.int(container, forKey: .total)
        uploaderId = LenientDecode.string(container, forKey: .uploaderId)
        items = (try? container.decode([WallpaperComment].self, forKey: .items)) ?? []
        nextCursor = LenientDecode.string(container, forKey: .nextCursor)
    }
}

/// QQ 群：{id, groupNumber, groupName, status, statusText, imagePath, joinUrl, displayOrder}。
struct QQGroup: Decodable {
    var id: Int?
    var groupNumber: String?
    var groupName: String?
    var status: Int?
    var statusText: String?
    var imagePath: String?
    var joinUrl: String?
    var displayOrder: Int?

    enum CodingKeys: String, CodingKey {
        case id, groupNumber, groupName, status, statusText, imagePath, joinUrl, displayOrder
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = LenientDecode.int(container, forKey: .id)
        groupNumber = LenientDecode.string(container, forKey: .groupNumber)
        groupName = LenientDecode.string(container, forKey: .groupName)
        status = LenientDecode.int(container, forKey: .status)
        statusText = LenientDecode.string(container, forKey: .statusText)
        imagePath = LenientDecode.string(container, forKey: .imagePath)
        joinUrl = LenientDecode.string(container, forKey: .joinUrl)
        displayOrder = LenientDecode.int(container, forKey: .displayOrder)
    }

    /// imagePath 是站内相对路径，前面拼 https://haowallpaper.com。
    var imageURL: URL? {
        guard let imagePath, !imagePath.isEmpty else { return nil }
        if imagePath.hasPrefix("http") { return URL(string: imagePath) }
        return URL(string: HaoAPI.siteBase + imagePath)
    }
}

/// viewer mutation 响应：{id, clientMutationId, active, changed, count?}。
/// active / changed 按实测是 Bool（非可选）；缺失时按 false 解。
struct ViewerMutationResult: Decodable {
    var id: String?
    var clientMutationId: String?
    var active: Bool
    var changed: Bool
    var count: Int?

    enum CodingKeys: String, CodingKey {
        case id, clientMutationId, active, changed, count
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = LenientDecode.string(container, forKey: .id)
        clientMutationId = LenientDecode.string(container, forKey: .clientMutationId)
        active = LenientDecode.bool(container, forKey: .active) ?? false
        changed = LenientDecode.bool(container, forKey: .changed) ?? false
        count = LenientDecode.int(container, forKey: .count)
    }
}

/// viewer state 里 wallpaperFavorites 每个值：active 字段名未实测，
/// active / favorited / isFavorite 三个键都试，没有就当 false。
struct ViewerWallpaperState: Decodable {
    var active: Bool?
    var favorited: Bool?
    var isFavorite: Bool?

    var isFavorited: Bool { active ?? favorited ?? isFavorite ?? false }

    enum CodingKeys: String, CodingKey {
        case active, favorited, isFavorite
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        active = LenientDecode.bool(container, forKey: .active)
        favorited = LenientDecode.bool(container, forKey: .favorited)
        isFavorite = LenientDecode.bool(container, forKey: .isFavorite)
    }
}

/// viewer state 响应：只解已知键，其余键（帖子 / 评论状态等）形状未实测，解码时忽略。
struct ViewerStateResult: Decodable {
    var wallpaperFavorites: [String: ViewerWallpaperState]?
    var users: [String: ViewerUserState]?

    enum CodingKeys: String, CodingKey {
        case wallpaperFavorites, users
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        wallpaperFavorites = try? container.decode([String: ViewerWallpaperState].self, forKey: .wallpaperFavorites)
        users = try? container.decode([String: ViewerUserState].self, forKey: .users)
    }
}

/// viewer state 里的用户状态：{followed, self}。
struct ViewerUserState: Decodable {
    var followed: Bool?
    var isSelf: Bool?

    enum CodingKeys: String, CodingKey {
        case followed
        case isSelf = "self"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        followed = LenientDecode.bool(container, forKey: .followed)
        isSelf = LenientDecode.bool(container, forKey: .isSelf)
    }
}
