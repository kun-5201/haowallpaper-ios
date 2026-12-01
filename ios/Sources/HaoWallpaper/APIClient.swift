import Foundation

enum APIError: LocalizedError {
    case network(Error)
    case httpStatus(Int)
    case emptyData
    case encryptFailed
    case decryptFailed
    /// 响应 data 以 hwa1. 开头：服务端换了 AES-GCM+gzip 新格式，App 不做那套。
    case formatChanged
    case serverError(String)
    case invalidResponse
    /// 登录后接口返回 401：未登录或登录已过期。
    case notLoggedIn

    var errorDescription: String? {
        switch self {
        case .network(let error):
            return "网络请求失败：\(error.localizedDescription)"
        case .httpStatus(let code):
            return "服务器返回异常状态码 \(code)"
        case .emptyData:
            return "服务器返回了空数据"
        case .encryptFailed:
            return "请求加密失败"
        case .decryptFailed:
            return "响应解密失败，接口可能已变化"
        case .formatChanged:
            return "接口格式变了，请用原站浏览"
        case .serverError(let message):
            return message.isEmpty ? "服务器返回错误" : message
        case .invalidResponse:
            return "服务器返回的数据格式不对"
        case .notLoggedIn:
            return "未登录或登录已过期，请先登录"
        }
    }
}

/// haowallpaper.com 接口客户端（2026-11-30 实测验证，匿名可用）。
enum HaoAPI {
    static let siteBase = "https://haowallpaper.com"
    static let apiBase = "https://haowallpaper.com/link"
    static let cdnBase = "https://img.haowallpaper.com"

    /// 登录后的 token（站方 userData cookie 里的 token）：有就用它，
    /// 没有就用匿名 ack_ token。由 AuthStore 在登录/退出/启动时同步。
    static var authToken: String?

    /// 匿名 token：ack_<毫秒时间戳><0~999999999 随机数>，每次请求新生成一个。
    static func anonymousToken() -> String {
        let millis = Int(Date().timeIntervalSince1970 * 1000)
        let random = Int.random(in: 0...999_999_999)
        return "ack_\(millis)\(random)"
    }

    private static func makeRequest(url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("https://haowallpaper.com/homeView?isSel=false&page=1", forHTTPHeaderField: "Referer")
        request.setValue(authToken ?? anonymousToken(), forHTTPHeaderField: "token")
        return request
    }

    /// 明文 JSON -> 加密 Base64 -> GET 参数 data。
    private static func encryptedQueryItems(plainJSON: [String: Any]) throws -> [URLQueryItem] {
        let jsonData = try JSONSerialization.data(withJSONObject: plainJSON, options: [])
        guard let jsonString = String(data: jsonData, encoding: .utf8),
              let cipherBase64 = HaoCrypto.encryptBase64(plaintext: jsonString)
        else { throw APIError.encryptFailed }
        return [URLQueryItem(name: "data", value: cipherBase64)]
    }

    /// 调加密接口：发加密请求，解密外层 data，再解析成 T。
    private static func fetchEncrypted<T: Decodable>(
        path: String,
        plainJSON: [String: Any]? = nil
    ) async throws -> T {
        var components = URLComponents(string: apiBase + path)!
        if let plainJSON {
            components.queryItems = try encryptedQueryItems(plainJSON: plainJSON)
        }
        guard let url = components.url else { throw APIError.invalidResponse }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: makeRequest(url: url))
        } catch {
            throw APIError.network(error)
        }
        guard let httpResponse = response as? HTTPURLResponse else { throw APIError.invalidResponse }
        guard httpResponse.statusCode == 200 else { throw APIError.httpStatus(httpResponse.statusCode) }
        let envelope: EncryptedEnvelope
        do {
            envelope = try JSONDecoder().decode(EncryptedEnvelope.self, from: data)
        } catch {
            throw APIError.invalidResponse
        }
        guard envelope.status == 200 else {
            throw APIError.serverError(envelope.msg ?? "")
        }
        guard let cipherText = envelope.data, !cipherText.isEmpty else { throw APIError.emptyData }
        if cipherText.hasPrefix("hwa1.") { throw APIError.formatChanged }
        guard let plainJSON = HaoCrypto.decryptBase64(cipherText),
              let plainData = plainJSON.data(using: .utf8)
        else { throw APIError.decryptFailed }
        do {
            return try JSONDecoder().decode(T.self, from: plainData)
        } catch {
            throw APIError.invalidResponse
        }
    }

    /// 壁纸列表。
    /// - Parameters:
    ///   - page: 从 1 起。
    ///   - rows: 站方默认 12；rows=24 实测返回 400「壁纸分页参数不正确」，所以默认 12。
    ///   - sortType: 1 最新、2 推荐、3 最热。
    ///   - wpType: "1" 电脑静态、"2" 手机静态、"3,4" 电脑动态、"5,6" 手机动态；
    ///     动态 tab 用 "3,4,5,6"、搜索用 "1,2,3,4,5,6"（组合值 2026-11-30 实测可用：
    ///     "3,4,5,6" total 12371，"1,2,3,4,5,6" total 24000）。
    ///   - typeId: 分类筛选时传分类 id，不筛选不传。
    ///   - lbName: 搜索标签时传联想词，不筛选不传。
    static func fetchWallpapers(
        page: Int,
        rows: Int = 12,
        sortType: Int,
        wpType: String,
        typeId: String? = nil,
        lbName: String? = nil
    ) async throws -> WallpaperListResult {
        var plainJSON: [String: Any] = [
            "page": page,
            "rows": rows,
            "sortType": sortType,
            "wpType": wpType,
            "lbId": "",
            "isFavorites": false,
        ]
        if let typeId { plainJSON["typeId"] = typeId }
        if let lbName { plainJSON["lbName"] = lbName }
        do {
            return try await fetchEncrypted(path: "/pc/wallpaper/wallpaperList", plainJSON: plainJSON)
        } catch APIError.formatChanged {
            throw APIError.formatChanged
        } catch {
            // 异常时退回站方默认的 12 再试一次。
            guard rows != 12 else { throw error }
            var retryJSON = plainJSON
            retryJSON["rows"] = 12
            return try await fetchEncrypted(path: "/pc/wallpaper/wallpaperList", plainJSON: retryJSON)
        }
    }

    /// 全部分类：{"1": [分类...], "2": [K 数档...], "3": [颜色...]}。
    /// App 里用 "1" 做分类筛选 chips。
    static func fetchCategories() async throws -> [String: [CategoryItem]] {
        try await fetchEncrypted(path: "/pc/wallpaper/getTypeAll")
    }

    /// 搜索联想（明文，不加密）：data 是字符串数组。
    static func fetchSuggestions(keyword: String) async throws -> [String] {
        var components = URLComponents(string: apiBase + "/pc/wallpaper/selSearchList")!
        components.queryItems = [URLQueryItem(name: "search", value: keyword)]
        guard let url = components.url else { throw APIError.invalidResponse }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: makeRequest(url: url))
        } catch {
            throw APIError.network(error)
        }
        guard let httpResponse = response as? HTTPURLResponse else { throw APIError.invalidResponse }
        guard httpResponse.statusCode == 200 else { throw APIError.httpStatus(httpResponse.statusCode) }
        do {
            let envelope = try JSONDecoder().decode(SuggestionEnvelope.self, from: data)
            guard envelope.status == 200 else { throw APIError.serverError(envelope.msg ?? "") }
            return envelope.data ?? []
        } catch let error as APIError {
            throw error
        } catch {
            throw APIError.invalidResponse
        }
    }

    /// 原图下载链接（2026-12-01 查站方 JS 确认的流程）：
    /// GET /common/file/getCompleteUrl/<wtId>，登录 token 走 `token` 请求头；
    /// 匿名调返回 401。成功返回原图直链；原图还在生成时返回 202（queued，
    /// 站方要再拿 ticket 去轮询，App 先提示稍后再试）。
    enum OriginalURLResult {
        case url(URL)
        case queued
    }

    static func fetchOriginalURL(wtId: String) async throws -> OriginalURLResult {
        guard let url = URL(string: apiBase + "/common/file/getCompleteUrl/\(wtId)") else {
            throw APIError.invalidResponse
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: makeRequest(url: url))
        } catch {
            throw APIError.network(error)
        }
        guard let httpResponse = response as? HTTPURLResponse else { throw APIError.invalidResponse }
        switch httpResponse.statusCode {
        case 200:
            break
        case 202:
            return .queued
        case 401:
            throw APIError.notLoggedIn
        default:
            throw APIError.httpStatus(httpResponse.statusCode)
        }
        // 200：data 可能是明文 URL 字符串，也可能是加密接口的通用外层
        // {status,msg,data}（data 是明文 URL 或 CBC 密文），也可能是
        // {"url": "..."} 对象——三种都兼容处理。
        if let text = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           text.hasPrefix("http"), let url = URL(string: text) {
            return .url(url)
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw APIError.invalidResponse
        }
        if let status = json["status"] as? Int {
            if status == 202 { return .queued }
            if status == 401 { throw APIError.notLoggedIn }
            guard status == 200 else { throw APIError.serverError(json["msg"] as? String ?? "") }
        } else if let status = json["status"] as? String {
            if status == "202" { return .queued }
            if status == "401" { throw APIError.notLoggedIn }
            guard status == "200" else { throw APIError.serverError(json["msg"] as? String ?? "") }
        }
        if let dataString = json["data"] as? String {
            if dataString.hasPrefix("hwa1.") { throw APIError.formatChanged }
            let plain = dataString.hasPrefix("http")
                ? dataString
                : (HaoCrypto.decryptBase64(dataString) ?? "")
            let candidate = plain
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            if candidate.hasPrefix("http"), let url = URL(string: candidate) {
                return .url(url)
            }
            if let plainData = candidate.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: plainData) as? [String: Any],
               let url = urlFromObject(obj) {
                return .url(url)
            }
        }
        if let dataObject = json["data"] as? [String: Any],
           let url = urlFromObject(dataObject) {
            return .url(url)
        }
        throw APIError.invalidResponse
    }

    private static func urlFromObject(_ obj: [String: Any]) -> URL? {
        for key in ["url", "completeUrl", "fileUrl", "downloadUrl"] {
            if let value = obj[key] as? String,
               value.hasPrefix("http"), let url = URL(string: value) {
                return url
            }
        }
        return nil
    }
}
