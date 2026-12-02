import Foundation

/// 登录状态：站方只支持微信扫码登录（原站网页），没有手机号/密码入口。
///
/// 登录流程（2026-12-01 查站方 JS 确认）：
/// 1. 原站网页点「登录」→ 弹微信扫码框（open.weixin.qq.com 的 WxLogin iframe）。
/// 2. 用户在微信里扫码确认后，站方调 GET /app/appUser/wxLogin?code=&state= 换 token。
/// 3. 站方把用户信息写进 cookie `userData`（JSON：{code, userName, userImg, userBrief, token}，
///    maxAge 150 天）；站内接口用这个 token 做 `token` 请求头。
///
/// App 的做法：WebView 打开原站，用户自己扫码登录；登录成功后 App 从
/// WebView 的 cookie 里读出 userData，取出 token 存下来，之后所有接口请求
/// 都带这个 token（不再用匿名 ack_ token），原图下载 getCompleteUrl 靠它鉴权。
/// token 存在 UserDefaults（站方自己也是明文 cookie，没更敏感的东西）。
@MainActor
final class AuthStore: ObservableObject {
    @Published private(set) var token: String?
    @Published private(set) var userName: String?
    @Published private(set) var userImg: String?
    @Published private(set) var userBrief: String?
    @Published private(set) var userCode: String?

    private enum Keys {
        static let token = "hao.authToken"
        static let userName = "hao.userName"
        static let userImg = "hao.userImg"
        static let userBrief = "hao.userBrief"
        static let userCode = "hao.userCode"
    }

    var isLoggedIn: Bool { token != nil && !(token?.isEmpty ?? true) }

    init() {
        let defaults = UserDefaults.standard
        token = defaults.string(forKey: Keys.token)
        userName = defaults.string(forKey: Keys.userName)
        userImg = defaults.string(forKey: Keys.userImg)
        userBrief = defaults.string(forKey: Keys.userBrief)
        userCode = defaults.string(forKey: Keys.userCode)
        HaoAPI.authToken = token
        HaoAPI.userCode = userCode
    }

    /// 从扫码登录轮询拿到的用户信息直接保存（跟读 cookie 一个效果）。
    func apply(_ user: LoginUserData) {
        guard let token = user.token, !token.isEmpty else { return }
        self.token = token
        userName = user.userName
        userImg = user.userImg
        userBrief = user.userBrief
        userCode = user.code
        HaoAPI.authToken = token
        HaoAPI.userCode = user.code
        persist()
    }

    /// 改资料后同步本地保存的资料（昵称 / 简介 / 头像）。
    func updateProfile(userName: String?, userBrief: String?, userImg: String?) {
        self.userName = userName
        self.userBrief = userBrief
        self.userImg = userImg
        persist()
    }

    /// 从 WebView 的 userData cookie 值解析登录信息；解析失败返回 false。
    ///
    /// 站方 userData cookie 是双重编码（2026-12-02 用户贴的真实 cookie 证实）：
    /// 值先 JSON.stringify 再包一层引号转义（整个值是一个 JSON 字符串，不是 JSON
    /// 对象），再 URL 编码。URL 解码后是 `"{\"code\":\"...\",\"token\":\"...\"}"`，
    /// 第一次 JSON 解析得到的是 String，必须把这个 String 再解析一次才是字典。
    /// 两种都认：直接是字典的普通 JSON 对象也接受。
    @discardableResult
    func applyUserDataCookie(_ value: String) -> Bool {
        let decoded = value.removingPercentEncoding ?? value
        guard let data = decoded.data(using: .utf8),
              let first = try? JSONSerialization.jsonObject(with: data) else { return false }
        // 双重编码：第一次解析得到 String，再解析一次才是字典；直接是字典就用它。
        let json: [String: Any]?
        if let dict = first as? [String: Any] {
            json = dict
        } else if let inner = first as? String,
                  let innerData = inner.data(using: .utf8),
                  let dict = try? JSONSerialization.jsonObject(with: innerData) as? [String: Any] {
            json = dict
        } else {
            json = nil
        }
        guard let json = json,
              let token = json["token"] as? String, !token.isEmpty
        else { return false }
        self.token = token
        userName = json["userName"] as? String
        userImg = json["userImg"] as? String
        userBrief = json["userBrief"] as? String
        userCode = json["code"] as? String
        HaoAPI.authToken = token
        HaoAPI.userCode = userCode
        persist()
        return true
    }

    /// 退出登录：清本地 token；WebView 里的 userData cookie 由调用方清。
    func logout() {
        token = nil
        userName = nil
        userImg = nil
        userBrief = nil
        userCode = nil
        HaoAPI.authToken = nil
        HaoAPI.userCode = nil
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: Keys.token)
        defaults.removeObject(forKey: Keys.userName)
        defaults.removeObject(forKey: Keys.userImg)
        defaults.removeObject(forKey: Keys.userBrief)
        defaults.removeObject(forKey: Keys.userCode)
    }

    private func persist() {
        let defaults = UserDefaults.standard
        if let token { defaults.set(token, forKey: Keys.token) }
        if let userName { defaults.set(userName, forKey: Keys.userName) }
        if let userImg { defaults.set(userImg, forKey: Keys.userImg) }
        if let userBrief { defaults.set(userBrief, forKey: Keys.userBrief) }
        if let userCode { defaults.set(userCode, forKey: Keys.userCode) }
    }
}
