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
