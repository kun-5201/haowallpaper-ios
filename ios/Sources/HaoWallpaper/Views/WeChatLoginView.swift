import SafariServices
import SwiftUI

/// 微信登录（v2.1.3 起走 App 内 Safari，2026-12-02 定）：
///
/// App 内二维码那套路子三版都失败了，已全部砍掉：
/// v2.1.0 本地画码——扫出来只是打开一个网页，微信说无法识别；
/// v2.1.1 显示微信真二维码——码没问题，但 App 没跑长轮询，扫完确认后
/// 站方收不到 code；v2.1.2 补了长轮询——还是无法登录。
/// 伪装成微信也没有用：实测 qrconnect 页用 MicroMessenger UA 请求，
/// 返回的页面与普通浏览器一模一样（43,822 字节），UA 伪装不起作用。
///
/// 网站自己的登录在浏览器里是通的：qrconnect 页在浏览器里加载后，
/// 页面的 JS 自己跑长轮询、用户确认后自己跳转到站方回调，站方把登录
/// 结果挂到 state 上。所以 App 只做两件事：
/// 1. 用 SFSafariViewController（SafariServices 的苹果浏览器）在 App 内
///    弹出 Safari 界面，显示登录页——不跳出 App、不跳去微信；
/// 2. 继续用同一个 state 轮询 `GET /link/app/appUser/stateLogin`
///    （加密参数 {"state": uuid}），拿到用户信息
///    {code, userName, userImg, userBrief, token} 就算登录成功。
/// 不用 WKWebView、ASWebAuthenticationSession，不做 UA 伪装。
///
/// 轮询没有过期时间：浏览器里用户操作可能超过 2 分钟，二维码过期后
/// 用户可在 Safari 界面里自己刷新（state 不变），所以一直问到成功或
/// 用户取消/刷新为止；回到 App 前台时立即再问一次，不等 2 秒节拍。
/// 轮询成功时先把 Safari 界面关掉，再存 token、关登录页。
///
/// 登录成功后自动关掉本页，调用方继续干它刚才要干的事
///（比如详情页点下载原图：登录成功后直接接着下载原图）。
struct WeChatLoginView: View {
    @EnvironmentObject private var authStore: AuthStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    /// 登录成功后调用（此时 AuthStore 已经存好 token）。
    var onSuccess: () -> Void = {}

    @State private var state: String = UUID().uuidString
        .replacingOccurrences(of: "-", with: "").lowercased()
    @State private var statusText = "点下面按钮，在 App 内打开 Safari 登录页"
    @State private var didSucceed = false
    /// 是否弹出 App 内 Safari 界面。
    @State private var showSafari = false
    /// 轮询代数：refresh() 换 state 时 +1，旧的 poll 循环看到代数变了就退出，
    /// 只留新 state 对应的新循环在跑。
    @State private var pollGeneration = 0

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
                Text("微信登录")
                    .font(.headline)
                    .padding(.top, 8)

                Image(systemName: "safari")
                    .font(.system(size: 64))
                    .foregroundColor(.secondary)
                    .padding(.top, 8)

                Button("在 Safari 中登录") {
                    showSafari = true
                    statusText = "已打开 Safari 登录页，完成登录后回到这里即可"
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Text(statusText)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)

                VStack(alignment: .leading, spacing: 6) {
                    Text("点上面按钮后，App 内会打开 Safari 登录页，在里面完成微信登录，再点完成回到这里就行了，不用扫码。")
                    Text("登录后每天可下载原图 10 次。")
                }
                .font(.caption)
                .foregroundColor(.secondary)
                .padding(.horizontal)

                Button("重新获取") {
                    refresh()
                }
                .buttonStyle(.bordered)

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
                await poll(generation: pollGeneration)
            }
            .onChange(of: scenePhase) { newPhase in
                // 回到 App 前台时立即再问一次，不等 2 秒节拍。
                guard newPhase == .active, !didSucceed else { return }
                let generation = pollGeneration
                Task { await pollOnce(generation: generation) }
            }
            .fullScreenCover(isPresented: $showSafari) {
                SafariView(url: qrURL)
            }
        }
    }

    /// 轮询 stateLogin：每 2 秒问一次（站方自己的间隔也是 2 秒），
    /// 没有过期时间——一直问到成功、取消或刷新为止（浏览器里用户
    /// 操作可能超过 2 分钟，二维码过期后用户可在 Safari 里自己刷新，
    /// state 不变，轮询照样收到）。
    private func poll(generation: Int) async {
        while !Task.isCancelled, !didSucceed, generation == pollGeneration {
            if await pollOnce(generation: generation) {
                return
            }
            try? await Task.sleep(nanoseconds: 2_000_000_000)
        }
    }

    /// 问一次 stateLogin。返回 true 表示已登录成功（调用方直接结束）。
    private func pollOnce(generation: Int) async -> Bool {
        guard !didSucceed, generation == pollGeneration else { return false }
        do {
            switch try await HaoAPI.pollLoginState(state: state) {
            case .loggedIn(let user):
                authStore.apply(user)
                succeed()
                return true
            case .pending:
                return false
            }
        } catch let error as APIError {
            // 429 站方限流：等久一点再问。
            if case .httpStatus(let code) = error, code == 429 {
                try? await Task.sleep(nanoseconds: 4_000_000_000)
            }
            // 其他失败（网络抖动、服务端没准备好）都当作还没登录，继续问。
            return false
        } catch {
            // 同上，继续问。
            return false
        }
    }

    private func succeed() {
        guard !didSucceed else { return }
        didSucceed = true
        // 先把 Safari 界面关掉，再存 token、关登录页。
        showSafari = false
        statusText = "登录成功"
        onSuccess()
        dismiss()
    }

    private func refresh() {
        state = UUID().uuidString
            .replacingOccurrences(of: "-", with: "").lowercased()
        // 代数 +1：旧的 poll 循环看到代数变了就退出，只留新 state
        // 对应的新循环在跑。不自动打开 Safari，等用户再点按钮。
        pollGeneration += 1
        statusText = "点下面按钮，在 App 内打开 Safari 登录页"
        let generation = pollGeneration
        Task { await poll(generation: generation) }
    }
}

/// SFSafariViewController 的 SwiftUI 包装：App 内直接用苹果的浏览器
/// 显示登录页，不跳出 App。不是 WKWebView，不引入 WebKit。
private struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }

    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}
