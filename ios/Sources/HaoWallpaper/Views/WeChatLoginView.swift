import SwiftUI
import WebKit

/// 微信扫码登录（v2.1.10，2026-12-02：登录页自动弹二维码 + 过期自动刷新）:
///
/// v2.1.9 的 WKWebView 只打开站方首页，站方首页默认不弹登录，用户还得在站方
/// 页面里再点一次右上角「登录」才会出二维码；用户视频（07:03）证实：点登录
/// 进来看到的是首页壁纸墙，到不了登录那一步，就算二维码出来也 2 分钟就过期。
/// 修法（只改登录页 WKWebView 两处）：① 页面加载完自动点站方顶栏「登录」，
/// 二维码框立刻弹出来；② 轮询时检测到二维码过期（「点击刷新」按钮出现）就
/// 自动点刷新换一张新码。站方自己的二维码 + stateLogin 轮询在 WebView 里跑，
/// 登上后写 userData cookie，App 照旧每 2 秒查 cookie 取登录结果。
///
/// 其余沿用 v2.1.9：WKWebView 桌面 Safari UA（站方按手机一律给 `guide` 指引
/// 弹窗、不给二维码；桌面 UA 才能走 `qrcode` 那一路、显示二维码）。不要用手
/// 机 UA，不要伪装成微信。customUserAgent 必须在 load 之前设置才生效。
struct WeChatLoginView: View {
    @EnvironmentObject private var authStore: AuthStore
    @Environment(\.dismiss) private var dismiss

    /// 登录成功后调用（此时 AuthStore 已经存好 token）。
    var onSuccess: () -> Void = {}

    @State private var didSucceed = false
    /// 持有 WKWebView，供 cookie 轮询用。
    @StateObject private var webViewBox = WebViewBox()

    /// 登录框是否已经自动打开过（打开后不再重复点站方「登录」）。
    @State private var loginAutoOpened = false
    /// 上次自动刷新二维码的时间（10 秒内只刷一次，防反复点）。
    @State private var lastQRRefresh = Date.distantPast

    /// 自动点站方顶栏「登录」的 JS：登录框已打开返回 'open'，点了返回
    /// 'clicked'，找不到入口返回 'notfound'。找入口按站方页面结构，不按
    /// 写死的 class 名：优先 `aria-label="微信登录"` 的按钮（站方顶栏），
    /// 兜底找文本正好是「登录」的按钮/链接，再兜底找文本「微信登录」的按钮
    ///（首页横幅上的那个，点它同样弹登录框）。只点可见的元素。
    fileprivate static let openLoginJS = """
        (function(){
          if (document.querySelector('.wx-login-site, .weixin-login-wrap, #wx-login-container')) return 'open';
          var btn = document.querySelector('button[aria-label="微信登录"]');
          if (btn && btn.getClientRects().length > 0) { btn.click(); return 'clicked'; }
          var els = document.querySelectorAll('button, a');
          for (var i = 0; i < els.length; i++) {
            var el = els[i];
            if (el.getClientRects().length > 0 && (el.textContent || '').trim() === '登录') { el.click(); return 'clicked'; }
          }
          for (var j = 0; j < els.length; j++) {
            var el2 = els[j];
            if (el2.getClientRects().length > 0 && (el2.textContent || '').trim() === '微信登录') { el2.click(); return 'clicked'; }
          }
          return 'notfound';
        })()
        """

    /// 二维码过期/失败时刷新：点「点击刷新」/「重新生成」。
    /// 这两个按钮只在站方二维码框过期（`qrCodeStatus='expired'`，2 分钟有效）
    /// 或加载失败时才渲染出来，平时不存在，所以按钮出现就是该刷新的信号。
    fileprivate static let refreshQRJS = """
        (function(){
          var btns = document.querySelectorAll('button');
          for (var i = 0; i < btns.length; i++) {
            var b = btns[i];
            var t = (b.textContent || '').trim();
            if ((t === '点击刷新' || t === '重新生成') && b.getClientRects().length > 0) { b.click(); return 'refreshed'; }
          }
          return 'none';
        })()
        """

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
                // 找不到就继续等，不报错、不弹提示。同一节拍里顺带维护登录框：
                // 没打开过就自动点站方「登录」弹二维码，过期了就自动点刷新。
                while !Task.isCancelled, !didSucceed {
                    if await checkLoginFromWebView() { break }
                    await maintainLoginModal()
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                }
            }
        }
    }

    /// 在 WKWebView 里跑一段 JS，返回它的字符串结果（取不到返回 nil）。
    private func evalJS(_ script: String) async -> String? {
        guard !didSucceed, let webView = webViewBox.webView else { return nil }
        return await withCheckedContinuation { continuation in
            webView.evaluateJavaScript(script) { result, _ in
                continuation.resume(returning: result as? String)
            }
        }
    }

    /// 登录框维护（和 cookie 轮询同一节拍，每 2 秒一次）：
    /// ① 还没打开过登录框：自动点站方顶栏「登录」，二维码框弹出来为止；
    /// 站方是 SPA，水合完成前按钮可能还不存在，找不到就下轮再试，不报错。
    /// ② 登录框已打开：二维码过期（站方 2 分钟有效）或加载失败时，自动点
    /// 「点击刷新」/「重新生成」换一张新码；10 秒内只刷一次，防反复点。
    private func maintainLoginModal() async {
        guard !didSucceed else { return }
        if !loginAutoOpened {
            let result = await evalJS(Self.openLoginJS)
            if result == "clicked" || result == "open" {
                loginAutoOpened = true
            }
            return
        }
        guard Date().timeIntervalSince(lastQRRefresh) > 10 else { return }
        if await evalJS(Self.refreshQRJS) == "refreshed" {
            lastQRRefresh = Date()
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
/// v2.1.10：页面加载完成（didFinish）就试着点站方顶栏「登录」，二维码框立刻
/// 弹出来；站方 SPA 水合慢、按钮一时不存在时，SwiftUI 侧每 2 秒的轮询会继续
/// 试，直到登录框打开为止。
private struct SiteWebView: UIViewRepresentable {
    let url: URL
    let box: WebViewBox

    /// 桌面 Safari UA（macOS 10.15.7 + Safari 17.0）：让站方以为是桌面浏览器。
    private static let desktopUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"

    func makeCoordinator() -> Coordinator {
        Coordinator(box: box)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        box.webView = webView
        // 桌面 UA 必须在 load 之前设置，否则首个请求还是手机 UA、站方照样弹指引。
        webView.customUserAgent = Self.desktopUserAgent
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    /// 页面加载完成就试着点站方顶栏「登录」（只负责尽早试一次，不管结果；
    /// SwiftUI 侧的轮询会确认登录框是否打开、没打开就继续试）。
    final class Coordinator: NSObject, WKNavigationDelegate {
        private let box: WebViewBox

        init(box: WebViewBox) {
            self.box = box
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            webView.evaluateJavaScript(WeChatLoginView.openLoginJS, completionHandler: nil)
        }
    }
}
