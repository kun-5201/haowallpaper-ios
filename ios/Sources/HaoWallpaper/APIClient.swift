import CryptoKit
import Foundation

enum APIError: LocalizedError {
    case network(Error)
    case httpStatus(Int)
    /// HTTP 非 200，且响应体里带了站方 envelope msg：把原话带出来。
    case httpStatusMessage(Int, String)
    case emptyData
    case encryptFailed
    case decryptFailed
    /// 响应 data 以 hwa1. 开头：服务端换了 AES-GCM+gzip 新格式，App 不做那套。
    case formatChanged
    case serverError(String)
    case invalidResponse
    /// 登录后接口返回 401：未登录或登录已过期。
    case notLoggedIn
    /// 下载原图时站方返回 3004：需要人机验证（Altcha），通过后重试。
    case needsHumanCheck(String)

    var errorDescription: String? {
        switch self {
        case .network(let error):
            return "网络请求失败：\(error.localizedDescription)"
        case .httpStatus(let code):
            if code == 429 {
                return "请求过于频繁（429），请稍后再试"
            }
            return "服务器返回异常状态码 \(code)"
        case .httpStatusMessage(let code, let message):
            return message.isEmpty ? "服务器返回异常状态码 \(code)" : message
        case .emptyData:
            return "服务器返回了空数据"
        case .encryptFailed:
            return "请求加密失败"
        case .decryptFailed:
            return "响应解密失败，接口可能已变化"
        case .formatChanged:
            return "接口格式变了，请等新版"
        case .serverError(let message):
            return message.isEmpty ? "服务器返回错误" : message
        case .invalidResponse:
            return "服务器返回的数据格式不对"
        case .notLoggedIn:
            return "未登录或登录已过期，请先登录"
        case .needsHumanCheck(let message):
            return message.isEmpty ? "需要人机验证后才能继续下载" : message
        }
    }
}

/// haowallpaper.com 接口客户端（2026-11-30 实测验证，匿名可用）。
/// 站方接口请求节流（2026-12-01 查站方 JS `l6-GYTQ3.js` 确认）：
/// 站方自己的客户端把接口请求串行化、两次请求之间至少隔 1300ms
///（`Do` 包装器 + `po=1300`），429 时等 1500ms 再试一次。
/// App 之前是失败就 1 秒 1 次连着重试 3 次，用户手机上 5G 共享 IP
/// 很容易被站方限流（400/429），越重试越限流。
/// 现在照着站方做：所有 /link 接口请求都先过这个节流器，
/// 两次请求至少隔 1.3 秒；400/429 在 fetchEncrypted 里退避重试。
actor APIThrottle {
    static let shared = APIThrottle()
    private var lastStart: Date = .distantPast

    func waitForTurn() async {
        let now = Date()
        let earliest = lastStart.addingTimeInterval(1.3)
        if now < earliest {
            try? await Task.sleep(nanoseconds: UInt64(earliest.timeIntervalSince(now) * 1_000_000_000))
        }
        lastStart = Date()
    }
}

enum HaoAPI {
    static let siteBase = "https://haowallpaper.com"
    static let apiBase = "https://haowallpaper.com/link"
    static let cdnBase = "https://img.haowallpaper.com"

    /// 登录后的 token（站方 userData cookie 里的 token）：有就用它，
    /// 没有就用匿名 ack_ token。由 AuthStore 在登录/退出/启动时同步。
    static var authToken: String?
    /// 登录后的用户 code（userData 里的 code）：x-hw-trace 签名里当 userId 用。
    /// 由 AuthStore 同步。
    static var userCode: String?

    /// 扫码登录轮询结果。
    enum LoginPollResult {
        /// 还没扫码 / 还没确认，继续轮询。
        case pending
        /// 已扫码确认，站方返回了用户信息。
        case loggedIn(LoginUserData)
    }

    /// 站方 `Mt()`（BgXiOkwf.js）的等价实现：最多拆 3 层 `data`，取带非空
    /// token 的那层。唯一没排除过的可能（v2.1.5 仍报无法登录后查到）：
    /// 登录成功时 `data` 可能根本不是密文字串，而已经是明文对象——旧代码
    /// 只认 `data` 是字串（`json["data"] as? String`），`data` 是对象就
    /// 直接当 pending，永远检不出登录。所以这里双格式兼容：
    /// - `data` 是字串：按老路解密 → 解析 → 继续拆；
    /// - `data` 是字典：直接对它拆；
    /// - 顶层自己带 token：也认。
    /// 循环 4 次 = 顶层 + 最多拆 3 层 data，与站方 Mt() 一致。
    /// 解密失败 / 拆不到 token 返回 nil（调用方当 pending）。
    static func unwrapUser(from value: Any?) -> LoginUserData? {
        var current = value
        for _ in 0..<4 {
            guard let dict = current as? [String: Any] else { return nil }
            if let token = dict["token"] as? String, !token.isEmpty {
                // 直接从找到 token 的这层 dict 手动拼：不要用 JSONDecoder
                // 解最外层——LoginUserData 全字段 Optional，解最外层永远
                // 成功；用户信息嵌在 data 里一层时解出来 token 是 nil，
                // 登录就丢了（2026-12-02 用户实报「登录了不成功」就是这个 bug）。
                return LoginUserData(
                    code: dict["code"] as? String,
                    userName: dict["userName"] as? String,
                    userImg: dict["userImg"] as? String,
                    userBrief: dict["userBrief"] as? String,
                    token: token
                )
            }
            guard let next = dict["data"] else { return nil }
            if let cipherText = next as? String, !cipherText.isEmpty {
                // 密文字串：先解密再解析；解不开也试一把当作明文 JSON
                //（站方可能直接返回明文串），都不行才认 pending。
                if cipherText.hasPrefix("hwa1.") { return nil }
                if let plainJSON = HaoCrypto.decryptBase64(cipherText),
                   let plainData = plainJSON.data(using: .utf8),
                   let parsed = try? JSONSerialization.jsonObject(with: plainData) {
                    current = parsed
                } else if let plainData = cipherText.data(using: .utf8),
                          let parsed = try? JSONSerialization.jsonObject(with: plainData) {
                    current = parsed
                } else {
                    return nil
                }
            } else if next is [String: Any] {
                // 明文对象：直接拆。
                current = next
            } else {
                return nil
            }
        }
        return nil
    }

    /// 扫码登录状态轮询（2026-12-01 查站方 JS `BgXiOkwf.js` 确认的流程）：
    /// App 自己生成一个 state（uuid）拼进微信 qrconnect 链接，用户扫码确认后，
    /// 站方把登录结果挂在这个 state 上；App 每 2 秒调一次
    /// GET /app/appUser/stateLogin（加密参数 {"state": uuid}）来问。
    /// 还没登录时服务端返回 data 为空；登录后 data 解出来就是用户信息
    /// {code, userName, userImg, userBrief, token}（站方 `Mt()` 最多拆 3 层 data）。
    /// 429（站方限流）会抛出来，调用方等久一点再问；其他失败都当作还没登录。
    /// 注意：这路请求不带 token 头——站方自己的 stateLogin / wxLogin 调用
    /// 都写 `authMode: 'none'`（BgXiOkwf.js 的 Rt/zt），即不带 token；
    /// App 之前带 `token: ack_...` 请求头，站方就不返回登录数据（2026-12-02
    /// 用户实报：微信已授权、授权码也没被用掉，App 却检不出登录，就是这个原因）。
    static func pollLoginState(state: String) async throws -> LoginPollResult {
        let url = try encryptedURL(path: "/app/appUser/stateLogin", plainJSON: ["state": state])
        await APIThrottle.shared.waitForTurn()
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: makeRequest(url: url, includeToken: false))
        } catch {
            throw APIError.network(error)
        }
        guard let httpResponse = response as? HTTPURLResponse else { throw APIError.invalidResponse }
        guard httpResponse.statusCode == 200 else { throw APIError.httpStatus(httpResponse.statusCode) }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw APIError.invalidResponse
        }
        let status = (json["status"] as? Int) ?? Int(json["status"] as? String ?? "")
        if let status, status == 305 {
            throw APIError.serverError((json["msg"] as? String) ?? "登录已失效，请重新扫码")
        }
        guard status == 200 else { return .pending }
        // 顶层 data 是 hwa1. 新格式：格式变了，抛出去让调用方知道。
        if let cipherText = json["data"] as? String, cipherText.hasPrefix("hwa1.") {
            throw APIError.formatChanged
        }
        // 双格式兼容（v2.1.6）：data 是密文字串还是明文对象、顶层自己带
        // token，都由 unwrapUser 一并处理；拆不到才当 pending。
        if let user = unwrapUser(from: json) {
            return .loggedIn(user)
        }
        return .pending
    }

    /// 微信登录回调（v2.1.7）：长轮询拿到 405 后，把 wx_code 送去站方。
    /// v2.1.6 之前是裸 `URLSession.shared.data(from: callbackURL)`——
    /// 没有任何请求头；实测（2026-12-02 用户最新截图的票 061mvICk0lRe0w3k
    /// 长轮询 405、授权码还在，但我拿码去 GET 回调站方回 305「已处理」）
    /// 说明码已经被送去站方了，可 App 还是检不出登录。改成走 makeRequest
    ///（Accept + Referer 与 stateLogin 一致，**不带 token**，与站方
    /// authMode 'none' 一致），确保站方正常受理这个 GET、把登录挂到
    /// state 上。返回解析出的用户（有 token 才返回），解析不出返回 nil。
    static func wxLoginCallback(code: String, state: String) async -> LoginUserData? {
        let query = plainQueryString([
            URLQueryItem(name: "code", value: code),
            URLQueryItem(name: "state", value: state),
        ])
        guard let url = URL(string: apiBase + "/app/appUser/wxLogin?" + query) else { return nil }
        await APIThrottle.shared.waitForTurn()
        do {
            let (data, response) = try await URLSession.shared.data(for: makeRequest(url: url, includeToken: false))
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            guard let json = try? JSONSerialization.jsonObject(with: data) else { return nil }
            return unwrapUser(from: json)
        } catch {
            return nil
        }
    }

    /// 匿名 token：ack_<毫秒时间戳><0~999999999 随机数>，每次请求新生成一个。
    static func anonymousToken() -> String {
        let millis = Int(Date().timeIntervalSince1970 * 1000)
        let random = Int.random(in: 0...999_999_999)
        return "ack_\(millis)\(random)"
    }

    private static func makeRequest(url: URL, method: String = "GET", includeToken: Bool = true) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("https://haowallpaper.com/homeView?isSel=false&page=1", forHTTPHeaderField: "Referer")
        // includeToken=false 的路（如 stateLogin）不带 token 头：站方那边的
        // 对应调用就是 authMode 'none'，不带 token。
        if includeToken {
            request.setValue(authToken ?? anonymousToken(), forHTTPHeaderField: "token")
        }
        return request
    }

    // MARK: - 第 0 项：400 根因修法（2026-12-01 实测证实）
    // Base64 密文里的 `+` 若原样出现在 data 参数里，站方按 form 语义把 `+`
    // 当空格，密文损坏，返回 HTTP 400「壁纸分页参数不正确」。URLComponents +
    // URLQueryItem 不会编码 `+`，所以这里全部手动拼 percentEncodedQuery：
    // 只放过字母数字，`+`/`/`/`=` 全编成 %2B/%2F/%3D。明文参数同理，
    // `+`/`&`/`=` 都要编掉（站方会把 `+` 当空格、`&`/`=` 会截断参数）。

    /// 明文 query 参数用的严格字符集：urlQueryAllowed 会放过 `+`/`&`/`=`，这里去掉。
    static let strictQueryAllowed: CharacterSet = {
        var set = CharacterSet.urlQueryAllowed
        set.remove("+")
        set.remove("&")
        set.remove("=")
        return set
    }()

    /// 明文 JSON -> 加密 Base64 -> 手动拼好的 `data=<密文>` 查询串。
    private static func encryptedQueryString(plainJSON: [String: Any]) throws -> String {
        let jsonData = try JSONSerialization.data(withJSONObject: plainJSON, options: [])
        guard let jsonString = String(data: jsonData, encoding: .utf8) else {
            throw APIError.encryptFailed
        }
        return try encryptedQueryString(jsonString: jsonString)
    }

    /// 裸 JSON 字符串（比如加密一个数字/字符串本身）-> `data=<密文>` 查询串。
    private static func encryptedQueryString(jsonString: String) throws -> String {
        "data=" + (try encryptedBase64String(jsonString: jsonString))
    }

    /// 明文 JSON 字符串 -> 加密 Base64（已严格 percent 编码，只剩字母数字和 %）。
    /// 论坛帖子列表的 jwtData 参数要的就是这个（data 参数里是已加密的 JSON，
    /// 不是再包一层 data=）。
    private static func encryptedBase64String(jsonString: String) throws -> String {
        guard let cipher = HaoCrypto.encryptBase64(plaintext: jsonString),
              let encoded = cipher.addingPercentEncoding(withAllowedCharacters: .alphanumerics)
        else { throw APIError.encryptFailed }
        return encoded
    }

    /// 明文 JSON 对象 -> 加密 Base64（已严格 percent 编码）。
    private static func encryptedBase64String(plainJSON: [String: Any]) throws -> String {
        let jsonData = try JSONSerialization.data(withJSONObject: plainJSON, options: [])
        guard let jsonString = String(data: jsonData, encoding: .utf8) else {
            throw APIError.encryptFailed
        }
        return try encryptedBase64String(jsonString: jsonString)
    }

    /// 加密接口的完整 URL：path 后直接拼手动编码好的 data 参数。
    private static func encryptedURL(path: String, plainJSON: [String: Any]? = nil) throws -> URL {
        var base = apiBase + path
        if let plainJSON {
            base += "?" + (try encryptedQueryString(plainJSON: plainJSON))
        }
        guard let url = URL(string: base) else { throw APIError.invalidResponse }
        return url
    }

    /// 加密接口的完整 URL：data 是加密后的裸 JSON 字符串（getUserProfileData 之类）。
    private static func encryptedURL(path: String, jsonString: String) throws -> URL {
        let base = apiBase + path + "?" + (try encryptedQueryString(jsonString: jsonString))
        guard let url = URL(string: base) else { throw APIError.invalidResponse }
        return url
    }

    /// 明文 query 参数拼成查询串（严格编码，`+`/`&`/`=` 全编掉）。
    private static func plainQueryString(_ items: [URLQueryItem]) -> String {
        items.compactMap { item -> String? in
            guard let value = item.value, !value.isEmpty else { return nil }
            let encoded = value.addingPercentEncoding(withAllowedCharacters: strictQueryAllowed) ?? value
            return "\(item.name)=\(encoded)"
        }.joined(separator: "&")
    }

    /// 加密接口的原始解密数据：发加密请求、解密外层 data，返回解密后的 JSON 字节。
    private static func fetchEncryptedData(
        path: String,
        plainJSON: [String: Any]? = nil,
        method: String = "GET"
    ) async throws -> Data {
        let url = try encryptedURL(path: path, plainJSON: plainJSON)
        let data = try await fetchRawResponse(url: url, method: method)
        return try decryptEnvelope(data)
    }

    /// 加密接口的原始解密数据：data 是加密后的裸 JSON 字符串（比如一个数字）。
    private static func fetchEncryptedData(
        path: String,
        jsonString: String,
        method: String = "GET"
    ) async throws -> Data {
        let url = try encryptedURL(path: path, jsonString: jsonString)
        let data = try await fetchRawResponse(url: url, method: method)
        return try decryptEnvelope(data)
    }

    /// 调加密接口：发加密请求，解密外层 data，再解析成 T。
    /// method GET/POST：POST 时加密 data 同样放 query，body 为空（站方 ofetch 就是这么发的）。
    private static func fetchEncrypted<T: Decodable>(
        path: String,
        plainJSON: [String: Any]? = nil,
        method: String = "GET"
    ) async throws -> T {
        let plainData = try await fetchEncryptedData(path: path, plainJSON: plainJSON, method: method)
        do {
            return try JSONDecoder().decode(T.self, from: plainData)
        } catch {
            throw APIError.invalidResponse
        }
    }

    /// 明文 query + 加密 envelope 响应：query 不加密，响应外层仍是 {status,msg,data 密文}。
    /// comment/list、getPostsDetails、forumBoard/detail 用它。
    /// query 手动拼（严格编码），不用 URLComponents：`+` 会被站方当空格。
    static func fetchPlainQuery<T: Decodable>(
        path: String,
        queryItems: [URLQueryItem]
    ) async throws -> T {
        let plainData = try await fetchPlainQueryRaw(path: path, queryItems: queryItems)
        do {
            return try JSONDecoder().decode(T.self, from: plainData)
        } catch {
            throw APIError.invalidResponse
        }
    }

    /// 明文 query + 加密 envelope 响应，只返回解密后的 JSON 字节（lookNtfy 这类不用建模的）。
    static func fetchPlainQueryRaw(path: String, queryItems: [URLQueryItem]) async throws -> Data {
        let query = plainQueryString(queryItems)
        let urlString = query.isEmpty ? apiBase + path : apiBase + path + "?" + query
        guard let url = URL(string: urlString) else { throw APIError.invalidResponse }
        let data = try await fetchRawResponse(url: url)
        return try decryptEnvelope(data)
    }

    /// 加密接口返回原始 JSON（Any，供任务中心等形状未知的接口用；不要编模型）。
    static func fetchEncryptedRawJSON(
        path: String,
        plainJSON: [String: Any]? = nil,
        method: String = "GET"
    ) async throws -> Any {
        let plainData = try await fetchEncryptedData(path: path, plainJSON: plainJSON, method: method)
        guard let json = try? JSONSerialization.jsonObject(with: plainData, options: [.allowFragments]) else {
            throw APIError.invalidResponse
        }
        return json
    }

    /// 一次原始请求：过节流器，400/429 退避重试最多 3 次（2 秒、4 秒），
    /// 非 200 时把响应体里的 envelope msg 读出来放进错误里（以后再报 400
    /// 就能直接看到站方原话，不要只抛状态码）。响应体解密由调用方做。
    private static func fetchRawResponse(url: URL, method: String = "GET") async throws -> Data {
        // 429/400 很可能是站方限流（真机上同样的请求这边实测一直返回 200，
        // 说明不是参数问题）：退避重试，最多 3 次（2 秒、4 秒）。
        // 调用方不再自己连着重试，避免重试风暴越限越狠。
        await APIThrottle.shared.waitForTurn()
        var attempts = 0
        while true {
            attempts += 1
            let data: Data
            let response: URLResponse
            do {
                (data, response) = try await URLSession.shared.data(for: makeRequest(url: url, method: method))
            } catch {
                throw APIError.network(error)
            }
            guard let httpResponse = response as? HTTPURLResponse else { throw APIError.invalidResponse }
            if (httpResponse.statusCode == 429 || httpResponse.statusCode == 400), attempts < 3 {
                try? await Task.sleep(nanoseconds: UInt64(attempts) * 2_000_000_000)
                continue
            }
            guard httpResponse.statusCode == 200 else {
                throw APIError.httpStatusMessage(httpResponse.statusCode, envelopeMessage(from: data))
            }
            return data
        }
    }

    /// 从响应体里抠 envelope 的 msg（{status,msg,data} 或纯文本 msg），抠不到返回 ""。
    private static func envelopeMessage(from data: Data) -> String {
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let msg = json["msg"] as? String, !msg.isEmpty {
            return msg
        }
        return ""
    }

    /// 解密加密接口的外层 envelope：{status,msg,data 密文} -> 解密后的 JSON 字节。
    private static func decryptEnvelope(_ data: Data) throws -> Data {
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
        return plainData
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
    ///   - colorId: 旧色卡筛选（getTypeAll "3" 的 id），不筛选不传。
    ///   - category/color/mood/layout: v2.0 facet 筛选（getFacetAll 的 id），不筛选不传。
    ///   - isFavorites: true 只看已收藏；未登录时站方返回信封 status 305，
    ///     原样抛出来（serverError，带站方 msg），调用方据此提示登录，不走 rows 重试。
    ///   - imgSearch: 以图搜图的 key（pictureSearch 返回），不搜图不传。
    static func fetchWallpapers(
        page: Int,
        rows: Int = 12,
        sortType: Int,
        wpType: String,
        typeId: String? = nil,
        lbName: String? = nil,
        colorId: String? = nil,
        category: String? = nil,
        color: String? = nil,
        mood: String? = nil,
        layout: String? = nil,
        isFavorites: Bool = false,
        imgSearch: String? = nil
    ) async throws -> WallpaperListResult {
        var plainJSON: [String: Any] = [
            "page": page,
            "rows": rows,
            "sortType": sortType,
            "wpType": wpType,
            "lbId": "",
            "isFavorites": isFavorites,
        ]
        if let typeId { plainJSON["typeId"] = typeId }
        if let lbName { plainJSON["lbName"] = lbName }
        if let colorId { plainJSON["colorId"] = colorId }
        if let category { plainJSON["category"] = category }
        if let color { plainJSON["color"] = color }
        if let mood { plainJSON["mood"] = mood }
        if let layout { plainJSON["layout"] = layout }
        if let imgSearch { plainJSON["imgSearch"] = imgSearch }
        do {
            return try await fetchEncrypted(path: "/pc/wallpaper/wallpaperList", plainJSON: plainJSON)
        } catch let error as APIError {
            // 信封 status != 200（含 isFavorites 未登录的 305）原样抛，不走 rows 重试。
            switch error {
            case .formatChanged, .serverError:
                throw error
            default:
                break
            }
            // 异常时退回站方默认的 12 再试一次。
            guard rows != 12 else { throw error }
            var retryJSON = plainJSON
            retryJSON["rows"] = 12
            return try await fetchEncrypted(path: "/pc/wallpaper/wallpaperList", plainJSON: retryJSON)
        } catch {
            // 异常时退回站方默认的 12 再试一次。
            guard rows != 12 else { throw error }
            var retryJSON = plainJSON
            retryJSON["rows"] = 12
            return try await fetchEncrypted(path: "/pc/wallpaper/wallpaperList", plainJSON: retryJSON)
        }
    }

    // MARK: - v2.0 新增（2026-12-01 实测接口；全部走 APIThrottle、lenient 解码）

    /// getFacetAll：17 分类 / 14 颜色 / 15 版式 / 9 心情 + 明暗亮度阈值。
    static func fetchFacetAll() async throws -> FacetData {
        try await fetchEncrypted(path: "/pc/wallpaper/getFacetAll")
    }

    /// 剩余下载次数：soType 1 静态 / 3 动态。匿名 401 或剩余 -999 返回 nil；
    /// 其他 HTTP 错误照常抛。
    static func fetchDownCount(soType: Int, wtId: String) async throws -> Int? {
        do {
            let plainData = try await fetchEncryptedData(
                path: "/common/file/getDownImgCount",
                plainJSON: ["soType": soType, "wtId": wtId]
            )
            if let count = try? JSONDecoder().decode(Int.self, from: plainData) {
                return count == -999 ? nil : count
            }
            if let text = try? JSONDecoder().decode(String.self, from: plainData),
               let count = Int(text) {
                return count == -999 ? nil : count
            }
            throw APIError.invalidResponse
        } catch APIError.httpStatus(let code) where code == 401 {
            return nil
        } catch APIError.httpStatusMessage(let code, _) where code == 401 {
            return nil
        }
    }

    /// 社区首页：热门帖、作者榜、帖子榜、分享用户、壁纸。
    static func fetchForumHome() async throws -> ForumHome {
        try await fetchEncrypted(path: "/pc/posts/getWallpaperForumData")
    }

    /// 板块列表。
    static func fetchBoardList() async throws -> ForumBoardList {
        try await fetchEncrypted(path: "/pc/forumBoard/list")
    }

    /// 板块详情（明文 query ?slug=）。
    static func fetchBoardDetail(slug: String) async throws -> ForumBoard {
        try await fetchPlainQuery(path: "/pc/forumBoard/detail", queryItems: [
            URLQueryItem(name: "slug", value: slug),
        ])
    }

    /// 帖子详情（明文 query ?codeId=）。
    static func fetchPostDetail(codeId: String) async throws -> PostDetailResponse {
        try await fetchPlainQuery(path: "/pc/posts/getPostsDetails", queryItems: [
            URLQueryItem(name: "codeId", value: codeId),
        ])
    }

    /// 帖子评论：POST，加密 data {dataId: ptId 数字, commentIds: []}。
    static func fetchPostComments(dataId: Int) async throws -> [PostComment] {
        try await fetchEncrypted(
            path: "/pc/posts/comment/getPostsCommentList",
            plainJSON: ["dataId": dataId, "commentIds": [String]()],
            method: "POST"
        )
    }

    /// 壁纸评论（明文 query ?wtId=&sort=hot|new&size=10；cursor 有就传）。
    static func fetchWallpaperComments(
        wtId: String,
        sort: String = "hot",
        size: Int = 10,
        cursor: String? = nil
    ) async throws -> WallpaperCommentListResult {
        var queryItems = [
            URLQueryItem(name: "wtId", value: wtId),
            URLQueryItem(name: "sort", value: sort),
            URLQueryItem(name: "size", value: String(size)),
        ]
        if let cursor, !cursor.isEmpty {
            queryItems.append(URLQueryItem(name: "cursor", value: cursor))
        }
        return try await fetchPlainQuery(path: "/pc/wallpaper/comment/list", queryItems: queryItems)
    }

    /// 记一次帖子浏览：POST {detailPostId: ptId, impressionPostIds: []}。永不抛错。
    static func recordPostView(ptId: Int) async {
        _ = try? await fetchEncryptedRawJSON(
            path: "/pc/posts/view",
            plainJSON: ["detailPostId": ptId, "impressionPostIds": [String]()],
            method: "POST"
        )
    }

    /// QQ 群列表（匿名）。
    static func fetchQQList() async throws -> [QQGroup] {
        try await fetchEncrypted(path: "/pc/public/getQQList")
    }

    /// 未读通知数（登录，参数 v 未知）：失败 / 401 都返回 nil。
    static func fetchNotifyCount() async throws -> Int? {
        guard let plainData = try? await fetchEncryptedData(
            path: "/pc/notify/getNtfyCount",
            plainJSON: ["v": ""]
        ) else { return nil }
        if let count = try? JSONDecoder().decode(Int.self, from: plainData) { return count }
        if let text = try? JSONDecoder().decode(String.self, from: plainData),
           let count = Int(text) { return count }
        return nil
    }

    /// 退出登录：POST，无参数。永不抛错（匿名调会 401，内部吞掉）。
    static func exitLogin() async {
        _ = try? await fetchEncryptedRawJSON(path: "/app/appUser/exitLogin", method: "POST")
    }

    /// viewer mutation：POST /pc/viewer/mutation/<action>，
    /// {id, active, clientMutationId}；user-follow 可带 context*（本次不带）。
    private static func mutateViewer(action: String, id: String, active: Bool) async throws -> ViewerMutationResult {
        try await fetchEncrypted(
            path: "/pc/viewer/mutation/\(action)",
            plainJSON: ["id": id, "active": active, "clientMutationId": UUID().uuidString],
            method: "POST"
        )
    }

    /// 壁纸收藏 / 取消收藏（登录）。
    static func toggleWallpaperFavorite(wtId: String, active: Bool) async throws -> ViewerMutationResult {
        try await mutateViewer(action: "wallpaper-favorite", id: wtId, active: active)
    }

    /// 关注 / 取关用户（登录）。
    static func toggleUserFollow(userId: String, active: Bool) async throws -> ViewerMutationResult {
        try await mutateViewer(action: "user-follow", id: userId, active: active)
    }

    /// viewer state：POST，只传非空的键。
    private static func fetchViewerState(
        wallpaperIds: [String] = [],
        postIds: [String] = [],
        commentIds: [String] = [],
        userIds: [String] = [],
        wallpaperCommentIds: [String] = []
    ) async throws -> ViewerStateResult {
        var plainJSON: [String: Any] = [:]
        if !wallpaperIds.isEmpty { plainJSON["wallpaperIds"] = wallpaperIds }
        if !postIds.isEmpty { plainJSON["postIds"] = postIds }
        if !commentIds.isEmpty { plainJSON["commentIds"] = commentIds }
        if !userIds.isEmpty { plainJSON["userIds"] = userIds }
        if !wallpaperCommentIds.isEmpty { plainJSON["wallpaperCommentIds"] = wallpaperCommentIds }
        return try await fetchEncrypted(path: "/pc/viewer/state", plainJSON: plainJSON, method: "POST")
    }

    /// 壁纸收藏状态：未登录直接返回 [:]；失败抛错，由调用方决定是否静默。
    static func fetchViewerWallpaperStates(ids: [String]) async throws -> [String: Bool] {
        guard authToken != nil, !ids.isEmpty else { return [:] }
        let result = try await fetchViewerState(wallpaperIds: ids)
        var states: [String: Bool] = [:]
        for (id, state) in result.wallpaperFavorites ?? [:] {
            states[id] = state.isFavorited
        }
        return states
    }

    /// 用户关注状态：未登录直接返回 [:]；失败抛错，由调用方决定是否静默。
    static func fetchViewerUserStates(ids: [String]) async throws -> [String: ViewerUserState] {
        guard authToken != nil, !ids.isEmpty else { return [:] }
        let result = try await fetchViewerState(userIds: ids)
        return result.users ?? [:]
    }

    /// 头像下载记一次：POST /pc/wallpaper/savaHandImgDown {wtId}。永不抛错。
    static func recordAvatarDownload(wtId: String) async {
        _ = try? await fetchEncryptedRawJSON(
            path: "/pc/wallpaper/savaHandImgDown",
            plainJSON: ["wtId": wtId],
            method: "POST"
        )
    }

    /// 任务中心原始 JSON：响应形状未摸清，只提供原始 JSON 出口，不编模型。
    static func fetchTaskCenterRaw() async throws -> Any {
        try await fetchEncryptedRawJSON(path: "/pc/userTask/getTaskCenter")
    }

    /// 头像裁剪图直链（直接返回图片，匿名可用）。
    static func croppingImageURL(fileId: String) -> URL? {
        URL(string: apiBase + "/common/file/getCroppingImg/" + fileId)
    }

    /// 视频取帧图直链。
    static func videoReduceImageURL(fileId: String) -> URL? {
        URL(string: apiBase + "/common/file/getVideoReduce/" + fileId)
    }

    /// 全部分类：{"1": [分类...], "2": [K 数档...], "3": [颜色...]}。
    /// App 里用 "1" 做分类筛选 chips。
    static func fetchCategories() async throws -> [String: [CategoryItem]] {
        try await fetchEncrypted(path: "/pc/wallpaper/getTypeAll")
    }

    /// 搜索联想（明文，不加密）：data 是字符串数组。
    /// query 手动拼（严格编码）：`+` 会被站方当空格。
    static func fetchSuggestions(keyword: String) async throws -> [String] {
        let query = plainQueryString([URLQueryItem(name: "search", value: keyword)])
        guard let url = URL(string: apiBase + "/pc/wallpaper/selSearchList?" + query) else {
            throw APIError.invalidResponse
        }
        let data = try await fetchRawResponse(url: url)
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
        // 站方调这个接口除了 token 头，还带 x-hw-trace 签名头（见 DownloadTrace）。
        var request = makeRequest(url: url)
        if let trace = DownloadTrace.headerValue(userCode: userCode ?? "", wallpaperId: wtId, trigger: 1) {
            request.setValue(trace, forHTTPHeaderField: "x-hw-trace")
        }
        // 429/400 站方限流：退避重试（2 秒、4 秒），最多 3 次。
        await APIThrottle.shared.waitForTurn()
        var data = Data()
        var response: URLResponse = URLResponse()
        var attempts = 0
        while true {
            attempts += 1
            do {
                (data, response) = try await URLSession.shared.data(for: request)
            } catch {
                throw APIError.network(error)
            }
            guard let httpResponse = response as? HTTPURLResponse else { throw APIError.invalidResponse }
            if (httpResponse.statusCode == 429 || httpResponse.statusCode == 400), attempts < 3 {
                try? await Task.sleep(nanoseconds: UInt64(attempts) * 2_000_000_000)
                continue
            }
            break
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
            // 3004 是站方的人机验证：文案在响应体里，抛 needsHumanCheck 让调用方弹 Altcha。
            let msg = envelopeMessage(from: data)
            if msg.contains("3004") {
                throw APIError.needsHumanCheck(msg)
            }
            throw APIError.httpStatusMessage(httpResponse.statusCode, msg)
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
            if status == 3004 { throw APIError.needsHumanCheck(json["msg"] as? String ?? "") }
            guard status == 200 else { throw APIError.serverError(json["msg"] as? String ?? "") }
        } else if let status = json["status"] as? String {
            if status == "202" { return .queued }
            if status == "401" { throw APIError.notLoggedIn }
            if status == "3004" { throw APIError.needsHumanCheck(json["msg"] as? String ?? "") }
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

    // MARK: - v2.1.0 新增（2026-12-01 查站方 JS 确认形状；登录态接口只认了 JS、未实测，
    // lenient 解码，缺字段就隐藏那块 UI；不要编假数据）

    // MARK: 通用 POST 工具

    /// 原始 JSON POST（certify/verify、convert 这类明文 JSON 体的接口）。
    /// 返回响应体原始字节；非 200 抛 httpStatusMessage（带站方 msg）。
    private static func postRawJSON(path: String, body: [String: Any]) async throws -> Data {
        await APIThrottle.shared.waitForTurn()
        var attempts = 0
        while true {
            attempts += 1
            var request = makeRequest(url: URL(string: apiBase + path)!, method: "POST")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            let data: Data
            let response: URLResponse
            do {
                (data, response) = try await URLSession.shared.data(for: request)
            } catch {
                throw APIError.network(error)
            }
            guard let httpResponse = response as? HTTPURLResponse else { throw APIError.invalidResponse }
            if (httpResponse.statusCode == 429 || httpResponse.statusCode == 400), attempts < 3 {
                try? await Task.sleep(nanoseconds: UInt64(attempts) * 2_000_000_000)
                continue
            }
            guard httpResponse.statusCode == 200 else {
                throw APIError.httpStatusMessage(httpResponse.statusCode, envelopeMessage(from: data))
            }
            return data
        }
    }

    /// 明文 JSON POST（convert 这种 data 不加密的接口）。
    /// 响应是通用 envelope {status,msg,data} 或裸 JSON；返回 data（或裸 JSON 本身）。
    static func postPlainJSON(path: String, body: [String: Any]) async throws -> Any {
        let data = try await postRawJSON(path: path, body: body)
        guard let json = try? JSONSerialization.jsonObject(with: data, options: [.allowFragments]) else {
            throw APIError.invalidResponse
        }
        if let env = json as? [String: Any], let status = env["status"] as? Int {
            guard status == 200 else { throw APIError.serverError(env["msg"] as? String ?? "") }
            return env["data"] ?? NSNull()
        }
        return json
    }

    /// multipart 文件上传（uploadWallpaper / uploadHeadImg / uploadImg / pictureSearch）。
    /// 响应：envelope 的 data 是密文（解密）或明文；返回解密后的 JSON（Any）。
    static func uploadFile(path: String, fileData: Data, filename: String, mimeType: String) async throws -> Any {
        let boundary = "HaoBoundary-\(UUID().uuidString)"
        var body = Data()
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"file\"; filename=\"\(filename)\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: \(mimeType)\r\n\r\n".data(using: .utf8)!)
        body.append(fileData)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
        await APIThrottle.shared.waitForTurn()
        var request = makeRequest(url: URL(string: apiBase + path)!, method: "POST")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw APIError.network(error)
        }
        guard let httpResponse = response as? HTTPURLResponse else { throw APIError.invalidResponse }
        guard httpResponse.statusCode == 200 else {
            throw APIError.httpStatusMessage(httpResponse.statusCode, envelopeMessage(from: data))
        }
        if let json = try? JSONSerialization.jsonObject(with: data, options: [.allowFragments]) as? [String: Any],
           let status = json["status"] as? Int {
            guard status == 200 else { throw APIError.serverError(json["msg"] as? String ?? "") }
            guard let dataValue = json["data"] else { return NSNull() }
            if let cipher = dataValue as? String, !cipher.isEmpty, !cipher.hasPrefix("http") {
                if let plain = HaoCrypto.decryptBase64(cipher),
                   let plainData = plain.data(using: .utf8),
                   let inner = try? JSONSerialization.jsonObject(with: plainData, options: [.allowFragments]) {
                    return inner
                }
                return cipher
            }
            return dataValue
        }
        if let json = try? JSONSerialization.jsonObject(with: data, options: [.allowFragments]) {
            return json
        }
        if let text = String(data: data, encoding: .utf8), !text.isEmpty { return text }
        throw APIError.invalidResponse
    }

    // MARK: 详情页真数据（G12/G13/G14）

    /// 壁纸详情：GET /pc/wallpaper/getWallpaperDetails/<kind>/<wtId>，
    /// kind 1 宽屏 / 2 竖屏，无 data 参数，匿名已验证。
    /// 一次返回真实作者、相似推荐（28 条）、相关标签。
    static func fetchWallpaperDetails(wtId: String, kind: Int) async throws -> WallpaperDetailsResponse {
        try await fetchPlainQuery(path: "/pc/wallpaper/getWallpaperDetails/\(kind)/\(wtId)", queryItems: [])
    }

    /// 壁纸所属板块：GET /pc/forumBoard/ofWallpaper?wtId=，明文，已验证。
    static func fetchWallpaperBoards(wtId: String) async throws -> [ForumBoard] {
        struct BoardsResult: Decodable { let boards: [ForumBoard]? }
        let result: BoardsResult = try await fetchPlainQuery(
            path: "/pc/forumBoard/ofWallpaper",
            queryItems: [URLQueryItem(name: "wtId", value: wtId)]
        )
        return result.boards ?? []
    }

    /// 板块目录：GET /pc/forumBoard/directory，已验证。
    static func fetchBoardDirectory() async throws -> [ForumBoard] {
        struct DirectoryResult: Decodable { let list: [ForumBoard]? }
        let result: DirectoryResult = try await fetchEncrypted(path: "/pc/forumBoard/directory")
        return result.list ?? []
    }

    /// 论坛热榜标题：GET /pc/posts/getHotPostList，已验证（10 条）。
    static func fetchHotPostTitles() async throws -> [ForumHotTitle] {
        try await fetchEncrypted(path: "/pc/posts/getHotPostList")
    }

    // MARK: 论坛帖子列表（G21/G30）

    /// 论坛帖子列表：GET /pc/posts/getPostsList（关注流走 /pc/posts/getFollowedPostsList），
    /// 参数是加密后的 inner JSON，放在 jwtData 里；随机模式再带一个 random nonce。
    /// sortType：1 随机、2 新帖、3 热帖、240 最新（默认）；postsType：1 分享、2 日常、3 求助。
    /// 匿名调返回 305（需登录），原样抛出来，调用方显示登录提示而不是报错。
    static func fetchForumPostsList(
        page: Int,
        search: String? = nil,
        sortType: Int = 240,
        postsType: Int? = nil,
        board: String? = nil,
        followMode: Bool = false
    ) async throws -> ForumPostListResult {
        var inner: [String: Any] = ["page": page, "sortType": sortType]
        if let search, !search.isEmpty { inner["search"] = search }
        if let postsType { inner["postsType"] = postsType }
        if let board { inner["board"] = board }
        if followMode { inner["followMode"] = true }
        let jwtData = try encryptedBase64String(plainJSON: inner)
        var urlString = apiBase + (followMode ? "/pc/posts/getFollowedPostsList" : "/pc/posts/getPostsList")
            + "?jwtData=" + jwtData
        if sortType == 1 {
            urlString += "&random=" + UUID().uuidString
        }
        guard let url = URL(string: urlString) else { throw APIError.invalidResponse }
        let data = try await fetchRawResponse(url: url)
        let plainData = try decryptEnvelope(data)
        do {
            return try JSONDecoder().decode(ForumPostListResult.self, from: plainData)
        } catch {
            throw APIError.invalidResponse
        }
    }

    /// 帖子搜索联想：GET /pc/posts/selSearchList?search=（明文），返回字符串数组。
    static func fetchPostSearchSuggestions(keyword: String) async throws -> [String] {
        let query = plainQueryString([URLQueryItem(name: "search", value: keyword)])
        guard let url = URL(string: apiBase + "/pc/posts/selSearchList?" + query) else {
            throw APIError.invalidResponse
        }
        let data = try await fetchRawResponse(url: url)
        let plainData = try decryptEnvelope(data)
        if let list = try? JSONDecoder().decode([String].self, from: plainData) { return list }
        throw APIError.invalidResponse
    }

    /// 社区今日新增（帮助流等）：GET /pc/posts/getCommunityToday，匿名可用。
    static func fetchCommunityToday() async throws -> Any {
        try await fetchEncryptedRawJSON(path: "/pc/posts/getCommunityToday")
    }

    // MARK: 评论（G1/G2/G24）

    /// 发壁纸评论/回复：POST /pc/comment/create，加密 {source:2, objectId: wtId, content,
    /// clientRequestId, replyToId?}。成功后调用方刷新评论列表。
    static func createWallpaperComment(wtId: String, content: String, replyToId: String? = nil) async throws {
        var body: [String: Any] = [
            "source": 2,
            "objectId": wtId,
            "content": content,
            "clientRequestId": UUID().uuidString,
        ]
        if let replyToId { body["replyToId"] = replyToId }
        _ = try await fetchEncryptedRawJSON(path: "/pc/comment/create", plainJSON: body, method: "POST")
    }

    /// 壁纸评论置顶/取消置顶：POST /pc/comment/pin {source:2, commentId, pinned}。
    static func pinWallpaperComment(commentId: String, pinned: Bool) async throws {
        _ = try await fetchEncryptedRawJSON(
            path: "/pc/comment/pin",
            plainJSON: ["source": 2, "commentId": commentId, "pinned": pinned],
            method: "POST"
        )
    }

    /// 删除评论：POST /pc/comment/delete {source, commentId}。
    /// source 取值未实测：壁纸评论 = 2（按 create 的 source），帖子评论按 JS 形状传 1。
    static func deleteComment(source: Int, commentId: String) async throws {
        _ = try await fetchEncryptedRawJSON(
            path: "/pc/comment/delete",
            plainJSON: ["source": source, "commentId": commentId],
            method: "POST"
        )
    }

    /// 举报评论：POST /pc/comment/report {source, commentId, typeId, content}。
    static func reportComment(source: Int, commentId: String, typeId: Int, content: String) async throws {
        _ = try await fetchEncryptedRawJSON(
            path: "/pc/comment/report",
            plainJSON: ["source": source, "commentId": commentId, "typeId": typeId, "content": content],
            method: "POST"
        )
    }

    /// 举报类型：GET /pc/report/getReportType?type=1，已验证 7 个类型。
    static func fetchReportTypes(type: Int) async throws -> [ReportType] {
        let plainData = try await fetchPlainQueryRaw(
            path: "/pc/report/getReportType",
            queryItems: [URLQueryItem(name: "type", value: String(type))]
        )
        if let list = try? JSONDecoder().decode([ReportType].self, from: plainData) { return list }
        if let wrapper = try? JSONDecoder().decode(ReportTypeList.self, from: plainData) {
            return wrapper.list ?? []
        }
        throw APIError.invalidResponse
    }

    /// 发帖子评论：POST /pc/posts/comment/userComment {postsId, content, clientRequestId}。
    static func createPostComment(postsId: Int, content: String) async throws {
        _ = try await fetchEncryptedRawJSON(
            path: "/pc/posts/comment/userComment",
            plainJSON: ["postsId": postsId, "content": content, "clientRequestId": UUID().uuidString],
            method: "POST"
        )
    }

    /// 回复帖子评论：POST /pc/posts/comment/answerComment {dadId, content, clientRequestId}。
    static func replyPostComment(dadId: String, content: String) async throws {
        _ = try await fetchEncryptedRawJSON(
            path: "/pc/posts/comment/answerComment",
            plainJSON: ["dadId": dadId, "content": content, "clientRequestId": UUID().uuidString],
            method: "POST"
        )
    }

    /// 举报帖子：POST /pc/report/userReport {soType:1, typeId, postsId, content}。
    static func reportPost(postsId: Int, typeId: Int, content: String) async throws {
        _ = try await fetchEncryptedRawJSON(
            path: "/pc/report/userReport",
            plainJSON: ["soType": 1, "typeId": typeId, "postsId": postsId, "content": content],
            method: "POST"
        )
    }

    /// 帖子点赞 / 取消点赞（登录）。
    static func togglePostLike(ptId: Int, active: Bool) async throws -> ViewerMutationResult {
        try await mutateViewer(action: "post-like", id: String(ptId), active: active)
    }

    /// 帖子收藏 / 取消收藏（登录）。
    static func togglePostFavorite(ptId: Int, active: Bool) async throws -> ViewerMutationResult {
        try await mutateViewer(action: "post-favorite", id: String(ptId), active: active)
    }

    /// 评论点赞（登录；帖子评论）。
    static func toggleCommentLike(commentId: String, active: Bool) async throws -> ViewerMutationResult {
        try await mutateViewer(action: "comment-like", id: commentId, active: active)
    }

    /// 壁纸评论点赞（登录）。
    static func toggleWallpaperCommentLike(commentId: String, active: Bool) async throws -> ViewerMutationResult {
        try await mutateViewer(action: "wallpaper-comment-like", id: commentId, active: active)
    }

    /// 壁纸评论折叠回复：GET /pc/wallpaper/comment/replies?rootId=&size=20&cursor=。
    /// 响应可能是 {items:[...]} 也可能是裸数组，两种都兼容。
    static func fetchWallpaperCommentReplies(
        rootId: String,
        size: Int = 20,
        cursor: String? = nil
    ) async throws -> [WallpaperReply] {
        var queryItems = [
            URLQueryItem(name: "rootId", value: rootId),
            URLQueryItem(name: "size", value: String(size)),
        ]
        if let cursor, !cursor.isEmpty {
            queryItems.append(URLQueryItem(name: "cursor", value: cursor))
        }
        let plainData = try await fetchPlainQueryRaw(path: "/pc/wallpaper/comment/replies", queryItems: queryItems)
        struct ReplyItems: Decodable { var items: [WallpaperReply] = [] }
        struct ReplyList: Decodable { var list: [WallpaperReply] = [] }
        if let result = try? JSONDecoder().decode(ReplyItems.self, from: plainData), !result.items.isEmpty {
            return result.items
        }
        if let result = try? JSONDecoder().decode(ReplyList.self, from: plainData), !result.list.isEmpty {
            return result.list
        }
        if let replies = try? JSONDecoder().decode([WallpaperReply].self, from: plainData) {
            return replies
        }
        if let result = try? JSONDecoder().decode(WallpaperCommentListResult.self, from: plainData) {
            return result.items.map { comment in
                WallpaperReply(id: comment.id, rootId: rootId, uid: comment.uid, userName: comment.userName, userImg: comment.userImg, content: comment.content, likeCount: comment.likeCount, createTime: comment.createTime)
            }
        }
        throw APIError.invalidResponse
    }

    // MARK: 兑换码（G25）

    /// 兑换码：POST /pc/public/convert，{code} 明文不加密（站方 JS 确认），登录态。
    /// 成功返回 1。
    static func redeemCode(_ code: String) async throws -> Bool {
        let result = try await postPlainJSON(path: "/pc/public/convert", body: ["code": code])
        if let number = result as? NSNumber { return number.intValue == 1 }
        if let string = result as? String { return string == "1" }
        if let dict = result as? [String: Any], let value = dict["data"] as? NSNumber {
            return value.intValue == 1
        }
        return false
    }

    // MARK: 发帖 / 上传 / 以图搜图（G4/G5/G6）

    /// 发帖：POST /pc/posts/issuePosts，加密整个发帖体（fromIssue/fromHelpIssue + wallpaperData）。
    /// 分享帖站方暂时发不了（issue 时站方会报错），调用方据此提示。
    static func issuePost(body: [String: Any]) async throws -> Any {
        try await fetchEncryptedRawJSON(path: "/pc/posts/issuePosts", plainJSON: body, method: "POST")
    }

    /// 上传发布壁纸：POST /common/file/uploadWallpaper，multipart file + token。
    static func uploadWallpaper(fileData: Data, filename: String, mimeType: String) async throws -> Any {
        try await uploadFile(path: "/common/file/uploadWallpaper", fileData: fileData, filename: filename, mimeType: mimeType)
    }

    /// 换头像上传：POST /common/file/uploadHeadImg，multipart file + token。
    static func uploadHeadImage(fileData: Data, filename: String, mimeType: String) async throws -> Any {
        try await uploadFile(path: "/common/file/uploadHeadImg", fileData: fileData, filename: filename, mimeType: mimeType)
    }

    /// 通用图片上传：POST /common/file/uploadImg，multipart file + token。
    static func uploadImage(fileData: Data, filename: String, mimeType: String) async throws -> Any {
        try await uploadFile(path: "/common/file/uploadImg", fileData: fileData, filename: filename, mimeType: mimeType)
    }

    /// 打赏二维码图片上传：POST /pc/reward/uploadImg，multipart file + token。
    static func uploadRewardImage(fileData: Data, filename: String, mimeType: String) async throws -> Any {
        try await uploadFile(path: "/pc/reward/uploadImg", fileData: fileData, filename: filename, mimeType: mimeType)
    }

    /// 头像/资料图片配额：GET /common/file/profileImageQuota。
    static func fetchProfileImageQuota() async throws -> Any {
        try await fetchEncryptedRawJSON(path: "/common/file/profileImageQuota")
    }

    /// 以图搜图：POST /pc/wallpaper/pictureSearch，multipart file，返回搜索 key 字符串。
    static func pictureSearch(fileData: Data, filename: String, mimeType: String) async throws -> String {
        let result = try await uploadFile(path: "/pc/wallpaper/pictureSearch", fileData: fileData, filename: filename, mimeType: mimeType)
        if let string = result as? String, !string.isEmpty { return string }
        if let dict = result as? [String: Any] {
            for key in ["key", "imgSearch", "data"] {
                if let string = dict[key] as? String, !string.isEmpty { return string }
            }
        }
        throw APIError.invalidResponse
    }

    // MARK: 消息通知（G7）

    /// 通知列表：GET /pc/notify/getPostsList?page=&type=&v=（明文 query，加密 envelope 响应）。
    /// type：1 评论/回复、2 点赞/收藏、3 新增粉丝、0 收到帮助、5 我的通知、4 系统公告。
    static func fetchNotifications(page: Int, type: Int) async throws -> NotificationListResult {
        try await fetchPlainQuery(path: "/pc/notify/getPostsList", queryItems: [
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "type", value: String(type)),
            URLQueryItem(name: "v", value: ""),
        ])
    }

    /// 通知标记已读：GET /pc/notify/lookNtfy?type=&v=。永不抛错。
    static func markNotificationsRead(type: Int) async {
        _ = try? await fetchPlainQueryRaw(path: "/pc/notify/lookNtfy", queryItems: [
            URLQueryItem(name: "type", value: String(type)),
            URLQueryItem(name: "v", value: ""),
        ])
    }

    /// 我的通知（userNotice）：GET /pc/userNotice/list?page=。
    static func fetchUserNotices(page: Int) async throws -> NotificationListResult {
        try await fetchPlainQuery(path: "/pc/userNotice/list", queryItems: [
            URLQueryItem(name: "page", value: String(page)),
        ])
    }

    /// 我的通知标记已读：POST /pc/userNotice/markRead {upToId}。永不抛错。
    static func markUserNoticesRead(upToId: String) async {
        _ = try? await fetchEncryptedRawJSON(
            path: "/pc/userNotice/markRead",
            plainJSON: ["upToId": upToId],
            method: "POST"
        )
    }

    // MARK: 任务中心完整版（G8）

    /// 接取任务：POST /pc/userTask/acceptTask，data 是加密后的裸数字 taskId。
    static func acceptTask(taskId: Int) async throws {
        _ = try await fetchEncryptedData(path: "/pc/userTask/acceptTask", jsonString: String(taskId), method: "POST")
    }

    /// 领取奖励：POST /pc/userTask/claim，data 是加密后的裸数字 logId。
    static func claimTask(logId: Int) async throws {
        _ = try await fetchEncryptedData(path: "/pc/userTask/claim", jsonString: String(logId), method: "POST")
    }

    /// 待领取列表：GET /pc/userTask/getPendingClaims（原始 JSON，形状未定）。
    static func fetchPendingClaims() async throws -> Any {
        try await fetchEncryptedRawJSON(path: "/pc/userTask/getPendingClaims")
    }

    /// 领取记录：GET /pc/userTask/getRewardHistory?page=&rows=（原始 JSON，形状未定）。
    static func fetchRewardHistory(page: Int, rows: Int = 12) async throws -> Any {
        try await fetchEncryptedRawJSON(path: "/pc/userTask/getRewardHistory", plainJSON: ["page": page, "rows": rows])
    }

    // MARK: 我的投稿管理（G9）

    /// 我的投稿数据：GET /app/appUser/getUserPostsData，无参数，登录态。
    static func fetchMyPostsData() async throws -> Any {
        try await fetchEncryptedRawJSON(path: "/app/appUser/getUserPostsData")
    }

    /// 待审核壁纸列表：POST /pc/wallpaper/getMyPendingWallpaperList，登录态。
    static func fetchMyPendingWallpapers() async throws -> Any {
        try await fetchEncryptedRawJSON(path: "/pc/wallpaper/getMyPendingWallpaperList", method: "POST")
    }

    /// 待审核帖子列表：POST /pc/posts/getMyPendingPostsList，登录态。
    static func fetchMyPendingPosts() async throws -> Any {
        try await fetchEncryptedRawJSON(path: "/pc/posts/getMyPendingPostsList", method: "POST")
    }

    /// 删除我分享的壁纸：POST /pc/wallpaper/deleteMyWallpaper，data 是加密后的 JSON 字符串 wtId。
    static func deleteMyWallpaper(wtId: String) async throws {
        _ = try await fetchEncryptedData(path: "/pc/wallpaper/deleteMyWallpaper", jsonString: "\"\(wtId)\"", method: "POST")
    }

    /// 删除我的帖子：POST /pc/posts/deleteMyPosts，data 是加密后的裸数字 ptId。
    static func deleteMyPosts(ptId: Int) async throws {
        _ = try await fetchEncryptedData(path: "/pc/posts/deleteMyPosts", jsonString: String(ptId), method: "POST")
    }

    // MARK: 他人主页 / 改资料（G10/G11）

    /// 他人主页：GET /app/appUser/getUserProfileData，data 是加密后的 JSON 字符串 uid，已匿名验证。
    static func fetchUserProfileData(uid: String) async throws -> UserProfileData {
        let plainData = try await fetchEncryptedData(path: "/app/appUser/getUserProfileData", jsonString: "\"\(uid)\"")
        do {
            return try JSONDecoder().decode(UserProfileData.self, from: plainData)
        } catch {
            throw APIError.invalidResponse
        }
    }

    /// 某人的壁纸：GET /pc/wallpaper/getUserWallpaperPageV2 {page, uid}，已匿名验证。
    static func fetchUserWallpapers(page: Int, uid: String) async throws -> WallpaperListResult {
        try await fetchEncrypted(path: "/pc/wallpaper/getUserWallpaperPageV2", plainJSON: ["page": page, "uid": uid])
    }

    /// 某人的帖子：GET /pc/posts/getUserPostsList（形状未实测，尽力而为，失败就隐藏该区）。
    static func fetchUserPostsList(uid: String) async throws -> Any {
        try await fetchEncryptedRawJSON(path: "/pc/posts/getUserPostsList", plainJSON: ["uid": uid])
    }

    /// 改资料：GET /app/appUser/submitUserData，data 是加密后的完整资料 JSON，登录态。
    static func submitUserData(fields: [String: Any]) async throws {
        _ = try await fetchEncryptedData(path: "/app/appUser/submitUserData", plainJSON: fields)
    }

    // MARK: 打赏（G15）

    /// 打赏页：GET /pc/reward/page/<slug>（原始 JSON，形状未定）。
    static func fetchRewardPage(slug: String) async throws -> Any {
        try await fetchEncryptedRawJSON(path: "/pc/reward/page/\(slug)")
    }

    /// 我的打赏设置：GET /pc/reward/my（原始 JSON，形状未定）。
    static func fetchMyReward() async throws -> Any {
        try await fetchEncryptedRawJSON(path: "/pc/reward/my")
    }

    /// 保存打赏设置：POST /pc/reward/save（字段形状未定，按解析到的字段回传）。
    static func saveReward(fields: [String: Any]) async throws {
        _ = try await fetchEncryptedRawJSON(path: "/pc/reward/save", plainJSON: fields, method: "POST")
    }

    /// 删除打赏设置：POST /pc/reward/delete。
    static func deleteReward(id: String) async throws {
        _ = try await fetchEncryptedRawJSON(path: "/pc/reward/delete", plainJSON: ["id": id], method: "POST")
    }

    // MARK: 板块订阅（G19）

    /// 板块关注态：GET /pc/forumBoard/viewer?board=（明文）。
    static func fetchBoardViewer(slug: String) async throws -> BoardViewerState {
        try await fetchPlainQuery(path: "/pc/forumBoard/viewer", queryItems: [
            URLQueryItem(name: "board", value: slug),
        ])
    }

    /// 我关注的板块：GET /pc/forumBoard/me。
    static func fetchMyBoards() async throws -> Any {
        try await fetchEncryptedRawJSON(path: "/pc/forumBoard/me")
    }

    /// 订阅 / 取消订阅板块：POST /pc/forumBoard/follow|unfollow，加密 {board: slug}。
    static func toggleBoardFollow(slug: String, active: Bool) async throws -> BoardViewerState {
        try await fetchEncrypted(
            path: "/pc/forumBoard/\(active ? "follow" : "unfollow")",
            plainJSON: ["board": slug],
            method: "POST"
        )
    }

    /// 板块已读：POST /pc/forumBoard/seen {board}。永不抛错。
    static func markBoardSeen(slug: String) async {
        _ = try? await fetchEncryptedRawJSON(
            path: "/pc/forumBoard/seen",
            plainJSON: ["board": slug],
            method: "POST"
        )
    }

    // MARK: Altcha 人机验证（G16）

    /// Altcha 挑战：GET /pc/certify/challenge。先按明文 JSON 解，失败再按 envelope 解。
    static func fetchCertifyChallenge() async throws -> AltchaChallenge {
        let url = URL(string: apiBase + "/pc/certify/challenge")!
        let data = try await fetchRawResponse(url: url)
        if let challenge = try? JSONDecoder().decode(AltchaChallenge.self, from: data) {
            return challenge
        }
        let plainData = try decryptEnvelope(data)
        do {
            return try JSONDecoder().decode(AltchaChallenge.self, from: plainData)
        } catch {
            throw APIError.invalidResponse
        }
    }

    /// Altcha 验证：POST /pc/certify/verify，明文 JSON 体 {"payload": base64}。
    /// 站方要的是把五字段拼成紧凑 JSON 再 Base64 后的 payload（站方 JS
    /// VerifyUt：body: JSON.stringify({payload: P.value})，P.value 是 Altcha
    /// 控件 detail.payload）；直接发原字段站方回 HTTP 400、永远通不过。
    /// 返回是否通过。
    static func verifyCertify(number: Int, challenge: AltchaChallenge) async throws -> Bool {
        let payloadObject: [String: Any] = [
            "algorithm": challenge.algorithm,
            "challenge": challenge.challenge,
            "number": number,
            "salt": challenge.salt,
            "signature": challenge.signature,
        ]
        guard let payloadData = try? JSONSerialization.data(withJSONObject: payloadObject) else {
            return false
        }
        let payload = payloadData.base64EncodedString()
        let data = try await postRawJSON(path: "/pc/certify/verify", body: [
            "payload": payload,
        ])
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return false
        }
        if let verified = json["verified"] as? Bool { return verified }
        if let status = json["status"] as? Int { return status == 200 }
        if let status = json["status"] as? String { return status == "200" }
        return false
    }

    /// 静默自动验证（v2.1.15）：站方 3004 是服务端强制的，客户端关不掉，
    /// 但可以不弹界面、在后台自己算完再提交。拿题 → 本地算 SHA-256
    /// 工作量证明（找 number 使 SHA256(salt + number) 的十六进制以
    /// challenge 开头，盐原样用含 `?expires=...&` 后缀）→ verify。
    /// 全程无界面、无需用户点按；失败返回 false，调用方不再重试。
    static func autoVerifyHumanCheck() async -> Bool {
        do {
            let challenge = try await fetchCertifyChallenge()
            var found: Int? = nil
            for number in 0..<challenge.maxnumber {
                if Task.isCancelled { return false }
                let input = "\(challenge.salt)\(number)"
                let digest = SHA256.hash(data: Data(input.utf8))
                let hex = digest.map { String(format: "%02x", $0) }.joined()
                if hex.hasPrefix(challenge.challenge) {
                    found = number
                    break
                }
                if number % 4096 == 0 {
                    await Task.yield()
                }
            }
            guard let number = found else { return false }
            return try await verifyCertify(number: number, challenge: challenge)
        } catch {
            return false
        }
    }
}
