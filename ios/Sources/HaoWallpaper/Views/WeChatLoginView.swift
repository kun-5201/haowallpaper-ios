import SwiftUI
import WebKit

/// 微信扫码登录（2026-12-01 查站方 JS 确认的流程，不用再跳去原站网页）：
///
/// 站方登录就是微信 WxLogin：一个 state（uuid）拼进
/// `open.weixin.qq.com/connect/qrconnect` 链接出二维码，用户扫码确认后，
/// 站方把登录结果挂在这个 state 上；App 轮询
/// `GET /link/app/appUser/stateLogin`（加密参数 {"state": uuid}），
/// 拿到用户信息 {code, userName, userImg, userBrief, token} 就算登录成功。
///
/// 二维码直接在 App 里显示，扫完不用跳转、不用复制链接；
/// 登录成功后自动关掉本页，调用方继续干它刚才要干的事
///（比如详情页点下载原图：登录成功后直接接着下载原图）。
struct WeChatLoginView: View {
    @EnvironmentObject private var authStore: AuthStore
    @Environment(\.dismiss) private var dismiss

    /// 登录成功后调用（此时 AuthStore 已经存好 token）。
    var onSuccess: () -> Void = {}

    @State private var state: String = UUID().uuidString
        .replacingOccurrences(of: "-", with: "").lowercased()
    @State private var statusText = "正在加载二维码…"
    @State private var isExpired = false
    @State private var didSucceed = false

    private var qrURL: URL {
        // 站方 WxLogin 的参数（CKwXNI4h.js 的 J() 里写死的）：
        // appid wx5b6879182de50dd6，scope snsapi_login，
        // redirect_uri 是站方的 wx_login_callback
        //（https://haowallpaper.com/link/app/appUser/wxLogin），
        // state 是这次登录的 uuid，self_redirect=true。
        var components = URLComponents(string: "https://open.weixin.qq.com/connect/qrconnect")!
        components.queryItems = [
            URLQueryItem(name: "appid", value: "wx5b6879182de50dd6"),
            URLQueryItem(name: "scope", value: "snsapi_login"),
            URLQueryItem(name: "redirect_uri", value: "https://haowallpaper.com/link/app/appUser/wxLogin"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "login_type", value: "jssdk"),
            URLQueryItem(name: "self_redirect", value: "true"),
        ]
        return components.url!
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 16) {
                Text("微信扫码登录")
                    .font(.headline)
                    .padding(.top, 8)

                if isExpired {
                    VStack(spacing: 12) {
                        Image(systemName: "qrcode.viewfinder")
                            .font(.largeTitle)
                            .foregroundColor(.secondary)
                        Text("二维码已过期")
                            .foregroundColor(.secondary)
                        Button("重新获取二维码") {
                            refresh()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity, minHeight: 300)
                } else {
                    QRWebView(
                        url: qrURL,
                        onUserDataCookie: { value in
                            // 兜底：扫码确认后微信会往回调地址跳，回调接口可能
                            // 直接把 userData cookie 写进这个 WebView。
                            if authStore.applyUserDataCookie(value) {
                                succeed()
                            }
                        }
                    )
                    .frame(height: 320)
                    .cornerRadius(12)
                    Text(statusText)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("扫码须用另一台设备：微信不让从相册识别登录二维码，长按、截图、相册都不行（见扫码提醒页）。")
                    Text("点下面「发到其他设备扫码」，把链接发到电脑或另一台手机上打开，显示出二维码，再用本机微信「扫一扫」对着屏幕扫——扫完 App 里自动登录。")
                    Text("登录后每天可下载原图 10 次。")
                }
                .font(.caption)
                .foregroundColor(.secondary)
                .padding(.horizontal)

                // 发到其他设备：二维码链接里带了这次登录的 state，
                // 在哪台设备上打开、显示的都是同一个码；扫完站方把
                // 登录结果挂在这个 state 上，App 的轮询照样收到。
                HStack(spacing: 12) {
                    ShareLink(item: qrURL) {
                        Label("发到其他设备扫码", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.borderedProminent)
                    Button {
                        UIPasteboard.general.string = qrURL.absoluteString
                        statusText = "链接已复制，到电脑浏览器里打开再扫码"
                    } label: {
                        Label("复制链接", systemImage: "doc.on.doc")
                    }
                    .buttonStyle(.bordered)
                }
                .padding(.top, 4)

                Spacer()
            }
            .padding()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("取消") { dismiss() }
                }
            }
            .task {
                await poll()
            }
        }
    }

    /// 轮询 stateLogin：每 2 秒问一次（站方自己的间隔也是 2 秒），
    /// 最多约 115 秒（二维码约 2 分钟过期）。
    private func poll() async {
        let deadline = Date().addingTimeInterval(115)
        while !Task.isCancelled, !didSucceed, Date() < deadline {
            do {
                switch try await HaoAPI.pollLoginState(state: state) {
                case .loggedIn(let user):
                    authStore.apply(user)
                    succeed()
                    return
                case .pending:
                    break
                }
            } catch let error as APIError {
                // 429 站方限流：等久一点再问。
                if case .httpStatus(let code) = error, code == 429 {
                    try? await Task.sleep(nanoseconds: 4_000_000_000)
                    continue
                }
                // 其他失败（网络抖动、服务端没准备好）都当作还没登录，继续问。
            } catch {
                // 同上，继续问。
            }
            try? await Task.sleep(nanoseconds: 2_000_000_000)
        }
        if !didSucceed {
            isExpired = true
            statusText = "二维码已过期"
        }
    }

    private func succeed() {
        guard !didSucceed else { return }
        didSucceed = true
        statusText = "登录成功"
        onSuccess()
        dismiss()
    }

    private func refresh() {
        state = UUID().uuidString
            .replacingOccurrences(of: "-", with: "").lowercased()
        isExpired = false
        statusText = "正在加载二维码…"
        Task { await poll() }
    }
}

/// 只显示二维码页的 WKWebView（不带登录页那套导航）。
private struct QRWebView: UIViewRepresentable {
    let url: URL
    var onUserDataCookie: ((String) -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(onUserDataCookie: onUserDataCookie)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        if uiView.url != url {
            uiView.load(URLRequest(url: url))
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        let onUserDataCookie: ((String) -> Void)?

        init(onUserDataCookie: ((String) -> Void)?) {
            self.onUserDataCookie = onUserDataCookie
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard let onUserDataCookie else { return }
            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
                if let cookie = cookies.first(where: { $0.name == "userData" && !$0.value.isEmpty }) {
                    onUserDataCookie(cookie.value)
                }
            }
        }
    }
}
