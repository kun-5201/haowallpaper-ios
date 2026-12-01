import SwiftUI
import WebKit

/// WKWebView 的 SwiftUI 包装：原站详情页 / 官网 / 原站搜索都走它。
///
/// 带 Coordinator：
/// - JS 弹框（alert/confirm）：没有 UIDelegate 会静默失败，站方登录流程里用得到。
/// - target=_blank 弹窗：在当前页打开，不另开窗口。
/// - 登录后读 cookie：站方登录成功后把用户信息写进 cookie `userData`
///  （JSON：{code, userName, userImg, userBrief, token}），每次页面加载完
///   读一次，读到就回调给 AuthStore。
struct WebView: UIViewRepresentable {
    let url: URL
    /// 读到 userData cookie 时回调（值是 JSON 字符串）。
    var onUserDataCookie: ((String) -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(onUserDataCookie: onUserDataCookie)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        if uiView.url != url {
            uiView.load(URLRequest(url: url))
        }
    }

    /// 清掉登录 cookie（退出登录用）。
    static func clearLoginCookies() {
        let store = WKWebsiteDataStore.default().httpCookieStore
        store.getAllCookies { cookies in
            for cookie in cookies where cookie.name == "userData" {
                // deleteCookie 只有 async 重载，在 Task 里调。
                Task { await store.deleteCookie(cookie) }
            }
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        let onUserDataCookie: ((String) -> Void)?

        init(onUserDataCookie: ((String) -> Void)?) {
            self.onUserDataCookie = onUserDataCookie
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard let onUserDataCookie else { return }
            // 注意：这个 SDK 里 getAllCookies 只有回调版，没有 async 版。
            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
                if let cookie = cookies.first(where: { $0.name == "userData" && !$0.value.isEmpty }) {
                    onUserDataCookie(cookie.value)
                }
            }
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptAlertPanelWithMessage message: String,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping () -> Void
        ) {
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "好", style: .default) { _ in completionHandler() })
            topViewController(from: webView)?.present(alert, animated: true)
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptConfirmPanelWithMessage message: String,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping (Bool) -> Void
        ) {
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(false) })
            alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in completionHandler(true) })
            topViewController(from: webView)?.present(alert, animated: true)
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if let url = navigationAction.request.url {
                webView.load(URLRequest(url: url))
            }
            return nil
        }

        private func topViewController(from view: UIView) -> UIViewController? {
            var responder: UIResponder? = view
            while let current = responder {
                if let viewController = current as? UIViewController {
                    return viewController
                }
                responder = current.next
            }
            return nil
        }
    }
}

/// 带标题栏和「完成」按钮的 WebView 弹窗。
struct WebViewSheet: View {
    let url: URL
    let title: String
    /// 读到 userData cookie 时回调（登录成功后）。
    var onUserDataCookie: ((String) -> Void)?

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            WebView(url: url, onUserDataCookie: onUserDataCookie)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("完成") { dismiss() }
                    }
                }
        }
    }
}
