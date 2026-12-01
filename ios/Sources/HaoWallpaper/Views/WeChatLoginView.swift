import SwiftUI
import WebKit

/// 微信扫码登录（v2.1.9，2026-12-02 定：WKWebView 改桌面 UA）:
///
/// v2.1.8 的 WKWebView 打开站方后，站方弹 `wechat-guide` 弹窗（Fot5WT6y.js），
/// 文案「当前浏览器无法使用微信登录」，让用户去微信搜公众号「哲风壁纸」进官网。
/// 根因（查站方 JS 确认）：站方 `l6-GYTQ3.js` 的 `Ja(e)` 按设备决定登录方式——
/// `inWechat` → oauth；iPad 真 Safari → qrcode；**手机（isMobile）→ 一律
/// `guide`（就是这个弹窗）**；桌面 → qrcode。也就是说站方在手机浏览器上根本
/// 不给二维码，只给指引弹窗——WKWebView 和 Safari 在手机上都一样，都会弹这个。
/// 修法：WKWebView 的 UA 改成桌面 Safari，让站方以为是桌面浏览器，走 `qrcode`
/// 那一路、显示二维码。站方自己的二维码 + stateLogin 轮询在 WebView 里跑，登上
/// 后写 userData cookie，App 照旧每 2 秒查 cookie 取登录结果。
///
/// 其余沿用 v2.1.8：不再自己复刻扫码登录，直接用 WKWebView（系统浏览器内核）
/// 打开站方首页，走站方自己的登录流程（点登录 → 微信扫码框 → 微信里确认授权 →
/// 站方自己检出登录、写 cookie）；App 每 2 秒从 WKWebView 的 cookie 里找
/// userData，读到就存 token、关页。登录成功后调用方继续干它刚才要干的事
///（比如详情页点下载原图：登录成功后直接接着下载原图）。
struct WeChatLoginView: View {
    @EnvironmentObject private var authStore: AuthStore
    @Environment(\.dismiss) private var dismiss

    /// 登录成功后调用（此时 AuthStore 已经存好 token）。
    var onSuccess: () -> Void = {}

    @State private var didSucceed = false
    /// 持有 WKWebView，供 cookie 轮询用。
    @StateObject private var webViewBox = WebViewBox()

    private static let siteURL = URL(string: "https://haowallpaper.com/")!

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                SiteWebView(url: Self.siteURL, box: webViewBox)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Text("在页面里点「登录」，用微信扫站方显示的二维码确认，扫完这里自动完成。")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
                    .padding(.vertical, 12)
            }
            .navigationTitle("微信扫码登录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("取消") { dismiss() }
                }
            }
            .task {
                // 每 2 秒从 WebView 的 cookie 里找 userData，找到就登录成功；
                // 找不到就继续等，不报错、不弹提示。
                while !Task.isCancelled, !didSucceed {
                    if await checkLoginFromWebView() { break }
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                }
            }
        }
    }

    /// 从 WKWebView 里取登录结果：先查 cookie store 的 userData，再查
    /// document.cookie 兜底。读到就 authStore.applyUserDataCookie 存好，
    /// 成功返回 true；查不到返回 false，调用方继续等。
    private func checkLoginFromWebView() async -> Bool {
        guard !didSucceed, let webView = webViewBox.webView else { return false }
        // ① cookie store（站方登录后写的 userData cookie 一定在这里）。
        let cookies: [HTTPCookie] = await withCheckedContinuation { continuation in
            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
                continuation.resume(returning: cookies)
            }
        }
        if let userData = cookies.first(where: { $0.name == "userData" }),
           authStore.applyUserDataCookie(userData.value) {
            succeed()
            return true
        }
        // ② document.cookie 兜底（JS 刚写的 cookie 同步到 store 之前）。
        let cookieString: String? = await withCheckedContinuation { continuation in
            webView.evaluateJavaScript("document.cookie") { result, _ in
                continuation.resume(returning: result as? String)
            }
        }
        if let cookieString {
            for part in cookieString.split(separator: ";") {
                let trimmed = part.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("userData=") {
                    let value = String(trimmed.dropFirst("userData=".count))
                    if authStore.applyUserDataCookie(value) {
                        succeed()
                        return true
                    }
                    break
                }
            }
        }
        return false
    }

    private func succeed() {
        guard !didSucceed else { return }
        didSucceed = true
        onSuccess()
        dismiss()
    }
}

/// 持有 WKWebView 的盒子：UIViewRepresentable 的 makeUIView 里把建好的
/// WebView 交出来，供 SwiftUI 侧的 cookie 轮询用。
private final class WebViewBox: ObservableObject {
    var webView: WKWebView?
}

/// 站方首页的 WKWebView（系统浏览器内核，桌面 Safari UA）：
/// 站方自己的登录流程（点登录 → 微信扫码框 → 微信里确认 → 站方自己检出
/// 登录、写 userData cookie）全程在里面跑，App 不插手，只从 cookie 里读结果。
/// UA 必须是桌面 Safari（v2.1.9）：站方按手机（isMobile）一律给 `guide` 指引
/// 弹窗、不给二维码；桌面 UA 才能走 `qrcode` 那一路、显示二维码。不要用手机
/// UA，不要伪装成微信。customUserAgent 必须在 load 之前设置才生效。
private struct SiteWebView: UIViewRepresentable {
    let url: URL
    let box: WebViewBox

    /// 桌面 Safari UA（macOS 10.15.7 + Safari 17.0）：让站方以为是桌面浏览器。
    private static let desktopUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: configuration)
        box.webView = webView
        // 桌面 UA 必须在 load 之前设置，否则首个请求还是手机 UA、站方照样弹指引。
        webView.customUserAgent = Self.desktopUserAgent
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
