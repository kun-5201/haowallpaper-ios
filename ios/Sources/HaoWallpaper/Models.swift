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

    /// 手工拼一个列表项（作者热门壁纸、求助获助图等只有 wtId/fileId/labels 的地方用）。
    init(wtId: String, type: Int = 0, userId: String? = nil, fileId: String? = nil,
         labelList: [String] = [], thumbPath: String? = nil, previewPath: String? = nil,
         videoPath: String? = nil, downCount: String? = nil, favorCount: String? = nil) {
        self.wtId = wtId
        self.type = type
        self.userId = userId
        self.fileId = fileId
        self.fileMb = nil
        self.typeId = nil
        self.colorId = nil
        self.rw = nil
        self.rh = nil
        self.createTime = nil
        self.labelList = labelList
        self.downCount = downCount
        self.favorCount = favorCount
        self.thumbPath = thumbPath
        self.previewPath = previewPath
        self.videoPath = videoPath
        self.thumbTiers = nil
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
/// repUserPostsDataDTO：作者其他帖子；repUserTopWapDTO：作者热门壁纸（按 WallpaperItem 解）。
struct PostDetailResponse: Decodable {
    var postsDTO: PostDTO?
    var repUserPostsDataDTO: [RepUserPost] = []
    var repUserTopWapDTO: [WallpaperItem] = []

    enum CodingKeys: String, CodingKey {
        case postsDTO, repUserPostsDataDTO, repUserTopWapDTO
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        postsDTO = try? container.decode(PostDTO.self, forKey: .postsDTO)
        repUserPostsDataDTO = (try? container.decode([RepUserPost].self, forKey: .repUserPostsDataDTO)) ?? []
        repUserTopWapDTO = (try? container.decode([WallpaperItem].self, forKey: .repUserTopWapDTO)) ?? []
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

/// 帖子主体数据。helpImgData：求助帖获助的壁纸（按 ForumWallpaperItem 形状解）。
struct PostData: Decodable {
    var ai: PostAI?
    var boardCategory: String?
    var boards: [PostBoardRef] = []
    var commentCount: Int?
    var createTime: String?
    var downloads: Int?
    var downloads7d: Int?
    var helpImgData: [ForumWallpaperItem] = []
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
        case helpImgData, imgData, isFavor, isFollow, isLike, lookCount, pin, postContent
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
        helpImgData = (try? container.decode([ForumWallpaperItem].self, forKey: .helpImgData)) ?? []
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
struct PostImage: Decodable, Hashable {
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
struct PostComment: Decodable, Identifiable {
    var id: String? { pctId }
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
struct WallpaperComment: Decodable, Identifiable {
    var id: String?
    var state: Int?
    var uid: String?
    var userName: String?
    var userImg: String?
    var content: String?
    var likeCount: Int?
    var isLike: Bool?
    var replyCount: Int?
    var pinned: Bool?
    var foldedCount: Int?
    var foldedReplyCount: Int?
    var createTime: String?
    var replies: [WallpaperReply] = []

    enum CodingKeys: String, CodingKey {
        case id, state, uid, userName, userImg, content, likeCount, isLike, replyCount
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
        isLike = LenientDecode.bool(container, forKey: .isLike)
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

    /// 手工拼一条回复（折叠回复接口按评论形状返回时转换用）。
    init(id: String?, rootId: String?, uid: String?, userName: String?, userImg: String?,
         content: String?, likeCount: Int?, createTime: String?) {
        self.id = id
        self.rootId = rootId
        self.uid = uid
        self.userName = userName
        self.userImg = userImg
        self.content = content
        self.likeCount = likeCount
        self.createTime = createTime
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

// MARK: - v2.1.0 新增（2026-12-01 查站方 JS / 实测确认形状；全部字段可选 / lenient，解码失败不崩）

/// 原始 JSON 的宽容读取（任务中心、我的投稿、打赏设置等形状未定的接口用；
/// 不要编模型，先按真实字段解析，解析不到就隐藏那块 UI）。
enum RawJSON {
    /// 从原始 JSON 里抠数组：本身就是数组，或 dict 里 list/tasks/items/data/records 任一键。
    static func array(_ raw: Any, keys: [String] = ["list", "tasks", "items", "data", "records"]) -> [[String: Any]]? {
        if let array = raw as? [[String: Any]] { return array }
        if let dict = raw as? [String: Any] {
            for key in keys {
                if let array = dict[key] as? [[String: Any]] { return array }
            }
        }
        return nil
    }

    static func string(_ dict: [String: Any], keys: [String]) -> String? {
        for key in keys {
            if let value = dict[key] as? String, !value.isEmpty { return value }
            if let value = dict[key] as? NSNumber { return value.stringValue }
        }
        return nil
    }

    static func int(_ dict: [String: Any], keys: [String]) -> Int? {
        for key in keys {
            if let value = dict[key] as? Int { return value }
            if let value = dict[key] as? NSNumber { return value.intValue }
            if let value = dict[key] as? String, let number = Int(value) { return number }
        }
        return nil
    }

    static func bool(_ dict: [String: Any], keys: [String]) -> Bool? {
        for key in keys {
            if let value = dict[key] as? Bool { return value }
            if let value = dict[key] as? NSNumber { return value.boolValue }
            if let value = dict[key] as? String {
                if value == "true" || value == "1" { return true }
                if value == "false" || value == "0" { return false }
            }
        }
        return nil
    }
}

// MARK: 详情页真数据（G12/G13/G14）

/// 壁纸详情（getWallpaperDetails 解密后，已匿名验证）：
/// {commentCount, esUserList(6), esWallpaperDetails, fromPosts, previewPath, thumbPath,
/// wallpaperRecommendList(28), wallpaperRestData}。
struct WallpaperDetailsResponse: Decodable {
    var commentCount: Int?
    var esUserList: [EsUserItem] = []
    var esWallpaperDetails: EsWallpaperDetails?
    var fromPosts: [RepUserPost] = []
    var previewPath: String?
    var thumbPath: String?
    var wallpaperRecommendList: [WallpaperItem] = []
    var wallpaperRestData: WallpaperRestData?

    enum CodingKeys: String, CodingKey {
        case commentCount, esUserList, esWallpaperDetails, fromPosts
        case previewPath, thumbPath, wallpaperRecommendList, wallpaperRestData
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        commentCount = LenientDecode.int(container, forKey: .commentCount)
        esUserList = (try? container.decode([EsUserItem].self, forKey: .esUserList)) ?? []
        esWallpaperDetails = try? container.decode(EsWallpaperDetails.self, forKey: .esWallpaperDetails)
        fromPosts = (try? container.decode([RepUserPost].self, forKey: .fromPosts)) ?? []
        previewPath = LenientDecode.string(container, forKey: .previewPath)
        thumbPath = LenientDecode.string(container, forKey: .thumbPath)
        wallpaperRecommendList = (try? container.decode([WallpaperItem].self, forKey: .wallpaperRecommendList)) ?? []
        wallpaperRestData = try? container.decode(WallpaperRestData.self, forKey: .wallpaperRestData)
    }
}

/// 详情里的作者/标签等其余信息（已验证字段）。
struct WallpaperRestData: Decodable {
    var uid: String?
    var userName: String?
    var userImg: String?
    var userBrief: String?
    var fansCount: Int?
    var isFollow: Bool?
    var isThis: Bool?
    var rewardEnabled: Bool?
    var colorName: String?
    var colorCode: String?
    var facets: [String] = []
    var typeName: String?
    var seoTitle: String?
    var shareCount: Int?
    var downloadedCount: Int?

    enum CodingKeys: String, CodingKey {
        case uid, userName, userImg, userBrief, fansCount, isFollow, isThis
        case rewardEnabled, colorName, colorCode, facets, typeName, seoTitle
        case shareCount, downloadedCount
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        uid = LenientDecode.string(container, forKey: .uid)
        userName = LenientDecode.string(container, forKey: .userName)
        userImg = LenientDecode.string(container, forKey: .userImg)
        userBrief = LenientDecode.string(container, forKey: .userBrief)
        fansCount = LenientDecode.int(container, forKey: .fansCount)
        isFollow = LenientDecode.bool(container, forKey: .isFollow)
        isThis = LenientDecode.bool(container, forKey: .isThis)
        rewardEnabled = LenientDecode.bool(container, forKey: .rewardEnabled)
        colorName = LenientDecode.string(container, forKey: .colorName)
        colorCode = LenientDecode.string(container, forKey: .colorCode)
        if let strings = try? container.decode([String].self, forKey: .facets) {
            facets = strings
        } else if let objects = try? container.decode([ForumLabel].self, forKey: .facets) {
            facets = objects.compactMap { $0.labelName }
        } else {
            facets = []
        }
        typeName = LenientDecode.string(container, forKey: .typeName)
        seoTitle = LenientDecode.string(container, forKey: .seoTitle)
        shareCount = LenientDecode.int(container, forKey: .shareCount)
        downloadedCount = LenientDecode.int(container, forKey: .downloadedCount)
    }
}

/// 详情里的 esWallpaperDetails（壁纸本体信息，字段与列表项基本一致）。
struct EsWallpaperDetails: Decodable {
    var wtId: String?
    var type: Int?
    var fileId: String?
    var labelList: [String] = []
    var previewPath: String?
    var thumbPath: String?
    var createTime: String?
    var downCount: String?
    var favorCount: String?

    enum CodingKeys: String, CodingKey {
        case wtId, type, fileId, labelList, previewPath, thumbPath
        case createTime, downCount, favorCount
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        wtId = LenientDecode.string(container, forKey: .wtId)
        type = LenientDecode.int(container, forKey: .type)
        fileId = LenientDecode.string(container, forKey: .fileId)
        if let strings = try? container.decode([String].self, forKey: .labelList) {
            labelList = strings
        } else if let objects = try? container.decode([ForumLabel].self, forKey: .labelList) {
            labelList = objects.compactMap { $0.labelName }
        } else {
            labelList = []
        }
        previewPath = LenientDecode.string(container, forKey: .previewPath)
        thumbPath = LenientDecode.string(container, forKey: .thumbPath)
        createTime = LenientDecode.string(container, forKey: .createTime)
        downCount = LenientDecode.string(container, forKey: .downCount)
        favorCount = LenientDecode.string(container, forKey: .favorCount)
    }
}

/// 详情里的 esUserList 一项（相关用户，uid 未实测，按常见键解）。
struct EsUserItem: Decodable {
    var uid: String?
    var userName: String?
    var userImg: String?
    var userBrief: String?

    enum CodingKeys: String, CodingKey {
        case uid, userId, userName, userImg, userBrief
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        uid = LenientDecode.string(container, forKey: .uid)
            ?? LenientDecode.string(container, forKey: .userId)
        userName = LenientDecode.string(container, forKey: .userName)
        userImg = LenientDecode.string(container, forKey: .userImg)
        userBrief = LenientDecode.string(container, forKey: .userBrief)
    }
}

// MARK: 他人主页（G10）

/// 他人主页（getUserProfileData 解密后，已匿名验证）：
/// {address, fansList, favoritesList, followList, isFollow, isThis, likeList,
/// repUserCount{downloadedCount, fansCount, followCount, likeCount, lookCount,
/// postsCount, shareCount}, rewardEnabled, userBgImg, userBrief, userImg, userName}。
struct UserProfileData: Decodable {
    var address: String?
    var fansList: [ProfilePersonItem] = []
    var favoritesList: [WallpaperItem] = []
    var followList: [ProfilePersonItem] = []
    var isFollow: Bool?
    var isThis: Bool?
    var likeList: [WallpaperItem] = []
    var repUserCount: UserCountData?
    var rewardEnabled: Bool?
    var userBgImg: String?
    var userBrief: String?
    var userImg: String?
    var userName: String?

    enum CodingKeys: String, CodingKey {
        case address, fansList, favoritesList, followList, isFollow, isThis
        case likeList, repUserCount, rewardEnabled, userBgImg, userBrief, userImg, userName
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        address = LenientDecode.string(container, forKey: .address)
        fansList = (try? container.decode([ProfilePersonItem].self, forKey: .fansList)) ?? []
        favoritesList = (try? container.decode([WallpaperItem].self, forKey: .favoritesList)) ?? []
        followList = (try? container.decode([ProfilePersonItem].self, forKey: .followList)) ?? []
        isFollow = LenientDecode.bool(container, forKey: .isFollow)
        isThis = LenientDecode.bool(container, forKey: .isThis)
        likeList = (try? container.decode([WallpaperItem].self, forKey: .likeList)) ?? []
        repUserCount = try? container.decode(UserCountData.self, forKey: .repUserCount)
        rewardEnabled = LenientDecode.bool(container, forKey: .rewardEnabled)
        userBgImg = LenientDecode.string(container, forKey: .userBgImg)
        userBrief = LenientDecode.string(container, forKey: .userBrief)
        userImg = LenientDecode.string(container, forKey: .userImg)
        userName = LenientDecode.string(container, forKey: .userName)
    }

    var userBgURL: URL? {
        guard let userBgImg, !userBgImg.isEmpty else { return nil }
        if userBgImg.hasPrefix("http") { return URL(string: userBgImg) }
        return URL(string: HaoAPI.cdnBase + userBgImg)
    }

    var userImgURL: URL? {
        guard let userImg, !userImg.isEmpty else { return nil }
        if userImg.hasPrefix("http") { return URL(string: userImg) }
        return URL(string: HaoAPI.cdnBase + userImg)
    }
}

/// 主页里的计数：{downloadedCount, fansCount, followCount, likeCount,
/// lookCount, postsCount, shareCount}。
struct UserCountData: Decodable {
    var downloadedCount: Int?
    var fansCount: Int?
    var followCount: Int?
    var likeCount: Int?
    var lookCount: Int?
    var postsCount: Int?
    var shareCount: Int?

    enum CodingKeys: String, CodingKey {
        case downloadedCount, fansCount, followCount, likeCount
        case lookCount, postsCount, shareCount
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        downloadedCount = LenientDecode.int(container, forKey: .downloadedCount)
        fansCount = LenientDecode.int(container, forKey: .fansCount)
        followCount = LenientDecode.int(container, forKey: .followCount)
        likeCount = LenientDecode.int(container, forKey: .likeCount)
        lookCount = LenientDecode.int(container, forKey: .lookCount)
        postsCount = LenientDecode.int(container, forKey: .postsCount)
        shareCount = LenientDecode.int(container, forKey: .shareCount)
    }
}

/// 主页粉丝 / 关注列表里的一项（uid 键名未实测，常见键都试）。
struct ProfilePersonItem: Decodable, Hashable {
    var uid: String?
    var userName: String?
    var userImg: String?
    var userBrief: String?

    enum CodingKeys: String, CodingKey {
        case uid, userId, postsUserId, userName, userImg, userBrief
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        uid = LenientDecode.string(container, forKey: .uid)
            ?? LenientDecode.string(container, forKey: .userId)
            ?? LenientDecode.string(container, forKey: .postsUserId)
        userName = LenientDecode.string(container, forKey: .userName)
        userImg = LenientDecode.string(container, forKey: .userImg)
        userBrief = LenientDecode.string(container, forKey: .userBrief)
    }

    var userImgURL: URL? {
        guard let userImg, !userImg.isEmpty else { return nil }
        if userImg.hasPrefix("http") { return URL(string: userImg) }
        return URL(string: HaoAPI.cdnBase + userImg)
    }
}

// MARK: 论坛帖子列表（G21/G30）

/// 论坛帖子列表的一项（getPostsList 的 list 项，字段按 PostData + 列表常见键解）。
struct ForumPostListItem: Decodable, Identifiable, Hashable {
    var ptId: Int?
    var codeId: String?
    var postsTitle: String?
    var postsUserId: String?
    var userName: String?
    var userImg: String?
    var createTime: String?
    var commentCount: Int?
    var postsLikeCount: Int?
    var postsFavorCount: Int?
    var lookCount: Int?
    var downloads: Int?
    var postsType: Int?
    var imgData: [PostImage] = []
    var isLike: Bool?
    var isFavor: Bool?

    var id: String { codeId ?? (ptId.map(String.init) ?? UUID().uuidString) }

    enum CodingKeys: String, CodingKey {
        case ptId, codeId, ptCodeId, postsTitle, postsUserId, userName, userImg, createTime
        case commentCount, postsLikeCount, postsFavorCount, lookCount, downloads
        case postsType, imgData, isLike, isFavor
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        ptId = LenientDecode.int(container, forKey: .ptId)
        codeId = LenientDecode.string(container, forKey: .codeId)
            ?? LenientDecode.string(container, forKey: .ptCodeId)
        postsTitle = LenientDecode.string(container, forKey: .postsTitle)
        postsUserId = LenientDecode.string(container, forKey: .postsUserId)
        userName = LenientDecode.string(container, forKey: .userName)
        userImg = LenientDecode.string(container, forKey: .userImg)
        createTime = LenientDecode.string(container, forKey: .createTime)
        commentCount = LenientDecode.int(container, forKey: .commentCount)
        postsLikeCount = LenientDecode.int(container, forKey: .postsLikeCount)
        postsFavorCount = LenientDecode.int(container, forKey: .postsFavorCount)
        lookCount = LenientDecode.int(container, forKey: .lookCount)
        downloads = LenientDecode.int(container, forKey: .downloads)
        postsType = LenientDecode.int(container, forKey: .postsType)
        imgData = (try? container.decode([PostImage].self, forKey: .imgData)) ?? []
        isLike = LenientDecode.bool(container, forKey: .isLike)
        isFavor = LenientDecode.bool(container, forKey: .isFavor)
    }

    var userImgURL: URL? {
        guard let userImg, !userImg.isEmpty else { return nil }
        if userImg.hasPrefix("http") { return URL(string: userImg) }
        return URL(string: HaoAPI.cdnBase + userImg)
    }

    var coverFileId: String? { imgData.first?.fileId }

    var postsTypeLabel: String {
        switch postsType {
        case 1: return "分享"
        case 2: return "日常"
        case 3: return "求助"
        default: return "帖子"
        }
    }
}

/// 论坛帖子列表响应：{list, hasMore, total?, pages?}。
struct ForumPostListResult: Decodable {
    var list: [ForumPostListItem] = []
    var hasMore: Bool?
    var total: Int?
    var pages: Int?

    enum CodingKeys: String, CodingKey {
        case list, hasMore, total, pages
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        list = (try? container.decode([ForumPostListItem].self, forKey: .list)) ?? []
        hasMore = LenientDecode.bool(container, forKey: .hasMore)
        total = LenientDecode.int(container, forKey: .total)
        pages = LenientDecode.int(container, forKey: .pages)
    }
}

// MARK: 消息通知（G7）

/// 通知列表的一项（getPostsList / userNotice/list 的 list 项）。
/// 字段按站方通知页 JS（CaYSLFWk.js）解：nctType 4 = 来自壁纸评论区，
/// 其余带 userName / commentContent / postsTitle / createTime / reply。
struct NotificationItem: Decodable, Identifiable {
    var id: String?
    var nctType: String?
    var kind: String?
    var userName: String?
    var userImg: String?
    var commentContent: String?
    var postsTitle: String?
    var createTime: String?
    var reply: String?
    var read: Bool?

    var stableId: String {
        id ?? "\(userName ?? "")-\(createTime ?? "")-\(commentContent ?? postsTitle ?? "")"
    }

    enum CodingKeys: String, CodingKey {
        case id, nctType, kind, userName, userImg, commentContent
        case postsTitle, createTime, reply, read
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = LenientDecode.string(container, forKey: .id)
        nctType = LenientDecode.string(container, forKey: .nctType)
        kind = LenientDecode.string(container, forKey: .kind)
        userName = LenientDecode.string(container, forKey: .userName)
        userImg = LenientDecode.string(container, forKey: .userImg)
        commentContent = LenientDecode.string(container, forKey: .commentContent)
        postsTitle = LenientDecode.string(container, forKey: .postsTitle)
        createTime = LenientDecode.string(container, forKey: .createTime)
        reply = LenientDecode.string(container, forKey: .reply)
        read = LenientDecode.bool(container, forKey: .read)
    }

    var userImgURL: URL? {
        guard let userImg, !userImg.isEmpty else { return nil }
        if userImg.hasPrefix("http") { return URL(string: userImg) }
        return URL(string: HaoAPI.cdnBase + userImg)
    }
}

/// 通知列表响应：{list, hasMore}。
struct NotificationListResult: Decodable {
    var list: [NotificationItem] = []
    var hasMore: Bool?

    enum CodingKeys: String, CodingKey {
        case list, hasMore
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        list = (try? container.decode([NotificationItem].self, forKey: .list)) ?? []
        hasMore = LenientDecode.bool(container, forKey: .hasMore)
    }
}

// MARK: 任务中心（G8）

/// 任务（getTaskCenter 解密后按真实字段解析）：
/// title / description / rewardAmount + rewardType / acceptanceStatus 是真实字段
///（v2.0 之前按错键解析，显示“暂不可用”）。acceptanceStatus：0 未接取、1 已接取、2 可领取、3 已领取。
struct TaskItem: Identifiable {
    var taskId: Int
    var title: String
    var description: String
    var periodLabel: String?
    var autoClaim: Bool
    var rewardAmount: Int
    var rewardType: String?
    var rewardValidDays: Int?
    var periodType: String?
    var targetCount: Int?
    var dailyLimit: Int?
    var completedInPeriod: Int?
    var currentCount: Int?
    var pendingClaimCount: Int?
    var requirePreClaim: Bool
    var acceptanceStatus: Int
    var reachedDailyLimit: Bool
    var logId: Int?

    var id: Int { taskId }

    init(dict: [String: Any]) {
        taskId = RawJSON.int(dict, keys: ["taskId", "id"]) ?? 0
        title = RawJSON.string(dict, keys: ["title", "taskName", "name"]) ?? "任务"
        description = RawJSON.string(dict, keys: ["description", "desc", "taskDesc"]) ?? ""
        periodLabel = RawJSON.string(dict, keys: ["periodLabel"])
        autoClaim = RawJSON.bool(dict, keys: ["autoClaim"]) ?? false
        rewardAmount = RawJSON.int(dict, keys: ["rewardAmount", "reward"]) ?? 0
        rewardType = RawJSON.string(dict, keys: ["rewardType"])
        rewardValidDays = RawJSON.int(dict, keys: ["rewardValidDays"])
        periodType = RawJSON.string(dict, keys: ["periodType"])
        targetCount = RawJSON.int(dict, keys: ["targetCount", "target"])
        dailyLimit = RawJSON.int(dict, keys: ["dailyLimit"])
        completedInPeriod = RawJSON.int(dict, keys: ["completedInPeriod"])
        currentCount = RawJSON.int(dict, keys: ["currentCount", "progress"])
        pendingClaimCount = RawJSON.int(dict, keys: ["pendingClaimCount"])
        requirePreClaim = RawJSON.bool(dict, keys: ["requirePreClaim"]) ?? false
        acceptanceStatus = RawJSON.int(dict, keys: ["acceptanceStatus", "status"]) ?? 0
        reachedDailyLimit = RawJSON.bool(dict, keys: ["reachedDailyLimit"]) ?? false
        logId = RawJSON.int(dict, keys: ["logId"])
    }

    /// 奖励文案：rewardType 是站方给的奖励类型名（如“下载次数”），rewardAmount 是数量。
    var rewardText: String {
        guard rewardAmount > 0 else { return "完成有奖" }
        if let rewardType, !rewardType.isEmpty {
            return "+\(rewardAmount) \(rewardType)"
        }
        return "+\(rewardAmount)"
    }

    /// 进度文案：currentCount/targetCount，有就显示。
    var progressText: String? {
        guard let current = currentCount, let target = targetCount, target > 0 else { return nil }
        return "\(min(current, target))/\(target)"
    }

    /// 按钮状态：acceptanceStatus 0 未接取、1 进行中、2 可领取、3 已领取。
    var actionState: TaskActionState {
        if let pending = pendingClaimCount, pending > 0 { return .claimable }
        switch acceptanceStatus {
        case 0: return .accept
        case 1: return .inProgress
        case 2: return .claimable
        case 3: return .claimed
        default: return .accept
        }
    }
}

enum TaskActionState {
    case accept
    case inProgress
    case claimable
    case claimed
}

/// 待领取项（getPendingClaims 原始 JSON 解析）。
struct TaskClaim: Identifiable {
    var logId: Int
    var title: String
    var rewardAmount: Int
    var rewardType: String?
    var status: String?

    var id: Int { logId }

    init(dict: [String: Any]) {
        logId = RawJSON.int(dict, keys: ["logId", "id"]) ?? 0
        title = RawJSON.string(dict, keys: ["title", "taskName", "name"]) ?? "任务奖励"
        rewardAmount = RawJSON.int(dict, keys: ["rewardAmount", "reward"]) ?? 0
        rewardType = RawJSON.string(dict, keys: ["rewardType"])
        status = RawJSON.string(dict, keys: ["status", "state"])
    }

    var rewardText: String {
        guard rewardAmount > 0 else { return "奖励" }
        if let rewardType, !rewardType.isEmpty { return "+\(rewardAmount) \(rewardType)" }
        return "+\(rewardAmount)"
    }
}

/// 领取记录项（getRewardHistory 原始 JSON 解析）。
struct TaskHistoryItem: Identifiable {
    var logId: Int
    var title: String
    var rewardAmount: Int
    var rewardType: String?
    var completedTime: String?
    var status: String?

    var id: Int { logId }

    init(dict: [String: Any]) {
        logId = RawJSON.int(dict, keys: ["logId", "id"]) ?? 0
        title = RawJSON.string(dict, keys: ["title", "taskName", "name"]) ?? "任务奖励"
        rewardAmount = RawJSON.int(dict, keys: ["rewardAmount", "reward"]) ?? 0
        rewardType = RawJSON.string(dict, keys: ["rewardType"])
        completedTime = RawJSON.string(dict, keys: ["completedTime", "createTime", "time"])
        status = RawJSON.string(dict, keys: ["status", "state"])
    }

    var rewardText: String {
        guard rewardAmount > 0 else { return "奖励" }
        if let rewardType, !rewardType.isEmpty { return "+\(rewardAmount) \(rewardType)" }
        return "+\(rewardAmount)"
    }
}

// MARK: 举报 / Altcha / 板块订阅（G16/G19/G24）

/// 举报类型（getReportType 解密后）：{tabName, typeId}。
/// 已验证 7 个：违法违规 12、言语辱骂 13、色情低俗 2、血腥内容 3、恶意营销 4、侵犯权益 5、其他原因 6。
struct ReportType: Decodable {
    var tabName: String?
    var typeId: Int?

    enum CodingKeys: String, CodingKey {
        case tabName, name, typeId, id
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        tabName = LenientDecode.string(container, forKey: .tabName)
            ?? LenientDecode.string(container, forKey: .name)
        typeId = LenientDecode.int(container, forKey: .typeId)
            ?? LenientDecode.int(container, forKey: .id)
    }
}

/// 举报类型列表包装（响应可能是 {list: [...]}）。
struct ReportTypeList: Decodable {
    var list: [ReportType]?

    enum CodingKeys: String, CodingKey {
        case list
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        list = try? container.decode([ReportType].self, forKey: .list)
    }
}

/// Altcha 人机验证挑战（GET /pc/certify/challenge）：标准 Altcha 字段。
struct AltchaChallenge: Decodable {
    var algorithm: String
    var challenge: String
    var maxnumber: Int
    var salt: String
    var signature: String

    enum CodingKeys: String, CodingKey {
        case algorithm, challenge, maxnumber, salt, signature
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        algorithm = LenientDecode.string(container, forKey: .algorithm) ?? "SHA-256"
        challenge = LenientDecode.string(container, forKey: .challenge) ?? ""
        maxnumber = LenientDecode.int(container, forKey: .maxnumber) ?? 1_000_000
        salt = LenientDecode.string(container, forKey: .salt) ?? ""
        signature = LenientDecode.string(container, forKey: .signature) ?? ""
    }
}

/// 板块关注态（forumBoard/viewer、follow/unfollow 返回）：{following, followers}。
struct BoardViewerState: Decodable {
    var following: Bool?
    var followers: Int?

    enum CodingKeys: String, CodingKey {
        case following, followers
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        following = LenientDecode.bool(container, forKey: .following)
        followers = LenientDecode.int(container, forKey: .followers)
    }
}

// MARK: 帖子详情里的作者其他帖子（G23）

/// 作者其他帖子（repUserPostsDataDTO 一项，字段按帖子列表常见键解）。
struct RepUserPost: Decodable {
    var ptId: Int?
    var codeId: String?
    var postsTitle: String?
    var createTime: String?
    var commentCount: Int?
    var postsLikeCount: Int?

    enum CodingKeys: String, CodingKey {
        case ptId, codeId, ptCodeId, postsTitle, createTime, commentCount, postsLikeCount
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        ptId = LenientDecode.int(container, forKey: .ptId)
        codeId = LenientDecode.string(container, forKey: .codeId)
            ?? LenientDecode.string(container, forKey: .ptCodeId)
        postsTitle = LenientDecode.string(container, forKey: .postsTitle)
        createTime = LenientDecode.string(container, forKey: .createTime)
        commentCount = LenientDecode.int(container, forKey: .commentCount)
        postsLikeCount = LenientDecode.int(container, forKey: .postsLikeCount)
    }
}
