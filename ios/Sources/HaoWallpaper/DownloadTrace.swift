import Foundation

/// 原图下载的站方 `x-hw-trace` 请求头（2026-12-01 从站方 JS `l6-GYTQ3.js` 逆向，
/// 照着抄的，不是猜的）：
///
/// 站方每次调 getCompleteUrl 都会带这个头：
/// `x-hw-trace: v1.<base64url(JSON)>.<base64url(HMAC-SHA256 前 16 字节)>`
/// - JSON（字段顺序固定，跟站方 `ro()` 的构造顺序一致）：
///   `{"k":"w","t":触发点,"ta":-1,"am":0,"mv":0,"qd":0,"sn":会话,"sq":序号,"ct":毫秒时间戳,"u":用户 code}`
/// - 签名明文：`<base64url(JSON)>|<用户 code>|<壁纸 wtId>`
/// - 签名密钥：站方 JS 里的 `Qa`（Base64URL 解码后 32 字节）。
/// - 会话 sn：16 随机字节的 Base64URL（站方每页生成一次，App 里持久化保存）；
///   序号 sq：每次下载 +1，持久化保存。
/// - 触发点：站方 `$a`：OTHER=0、DETAIL_BUTTON=1、RETRY=5；详情页下载按钮用 1。
///
/// 服务端是否强制校验这个头还没法在未登录时验证（匿名调直接 401），
/// 但站方每次都带，App 照着带最稳妥；即使不校验，带了也无害。
enum DownloadTrace {
    /// 站方 JS 里的签名密钥（Base64URL，解码后 32 字节）。
    private static let signingKey = "POkllibBbJ47G_-JSaBJZ02cZAFiZPOp1I6HEhIrUa0"

    private enum Keys {
        static let session = "hao.traceSession"
        static let sequence = "hao.traceSeq"
    }

    /// 会话 id：第一次生成后持久化（站方一页一个会话，App 一装一个会话）。
    private static var session: String {
        let defaults = UserDefaults.standard
        if let saved = defaults.string(forKey: Keys.session), !saved.isEmpty {
            return saved
        }
        var bytes = (0..<16).map { _ in UInt8.random(in: 0...255) }
        let value = HaoCrypto.base64URLEncode(Data(bytes))
        defaults.set(value, forKey: Keys.session)
        return value
    }

    /// 序号：每次下载 +1（站方从 1 开始）。
    private static var nextSequence: Int {
        let defaults = UserDefaults.standard
        let next = defaults.integer(forKey: Keys.sequence) + 1
        defaults.set(next, forKey: Keys.sequence)
        return next
    }

    /// 生成一次下载的 `x-hw-trace` 头值；失败返回 nil（调用方不带头继续请求）。
    static func headerValue(userCode: String, wallpaperId: String, trigger: Int = 1) -> String? {
        let json = """
        {"k":"w","t":\(trigger),"ta":-1,"am":0,"mv":0,"qd":0,"sn":"\(session)","sq":\(nextSequence),"ct":\(Int(Date().timeIntervalSince1970 * 1000)),"u":"\(userCode)"}
        """
        guard let jsonData = json.data(using: .utf8),
              let key = HaoCrypto.base64URLDecode(signingKey) else { return nil }
        let encoded = HaoCrypto.base64URLEncode(jsonData)
        let message = "\(encoded)|\(userCode)|\(wallpaperId)"
        guard let messageData = message.data(using: .utf8),
              let mac = HaoCrypto.hmacSHA256(key: key, message: messageData) else { return nil }
        let signature = HaoCrypto.base64URLEncode(mac.prefix(16))
        return "v1.\(encoded).\(signature)"
    }
}
