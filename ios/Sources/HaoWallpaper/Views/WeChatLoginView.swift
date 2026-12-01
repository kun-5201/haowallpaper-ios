import SwiftUI
import WebKit

/// 微信扫码登录（v2.1.8，2026-12-02 定：改走站方浏览器流程）:
///
/// 原生复刻登录 v2.1.1–v2.1.6 六次都失败：最后一次实测（06:00），用户截图
/// 二维码的票长轮询返回 405 + 授权码（授权确实成功了），拿码去问站方回调
/// 返回「微信授权请求已处理」（码已被用掉），但 App 的 stateLogin 轮询始终
/// 检不出登录。原生链路（取票、长轮询、stateLogin）怎么修都不通。
///
/// 站方自己的登录在 Safari 里是通的：站方 JS 自己跑 stateLogin 轮询，扫码
/// 确认后在站内写 userData cookie（JSON：{code, userName, userImg,
/// userBrief, token}，maxAge 150 天）。本页不再自己复刻扫码登录，直接用
/// WKWebView（系统浏览器内核，默认 Safari 系 UA，不伪装成微信）打开站方
/// 首页，走站方自己的登录流程（点登录 → 微信扫码框 → 微信里确认授权 →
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

/// 站方首页的 WKWebView（系统浏览器内核，默认 Safari 系 UA，不伪装成微信）：
/// 站方自己的登录流程（点登录 → 微信扫码框 → 微信里确认 → 站方自己检出
/// 登录、写 userData cookie）全程在里面跑，App 不插手，只从 cookie 里读结果。
private struct SiteWebView: UIViewRepresentable {
    let url: URL
    let box: WebViewBox

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: configuration)
        box.webView = webView
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
