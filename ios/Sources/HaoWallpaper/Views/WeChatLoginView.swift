import SwiftUI

/// 微信扫码登录（2026-12-01 查站方 JS 确认的流程，不用再跳去原站网页）：
///
/// 站方登录就是微信 WxLogin：一个 state（uuid）拼进
/// `open.weixin.qq.com/connect/qrconnect` 链接出二维码，用户扫码确认后，
/// 站方把登录结果挂在这个 state 上；App 轮询
/// `GET /link/app/appUser/stateLogin`（加密参数 {"state": uuid}），
/// 拿到用户信息 {code, userName, userImg, userBrief, token} 就算登录成功。
///
/// 二维码必须是微信服务器发的真二维码：App 请求 qrconnect 登录页 HTML，
/// 从里面取 `/connect/qrcode/<ticket>`，再下载那张图片显示。
/// 之前用 CoreImage 本地画 qrconnect 链接是错的——扫它只会在微信里打开
/// 一个网页，网页里还有一个真的二维码，所以微信说无法识别，根本登不上
///（2026-12-02 用户实报 + 实测证实）。
///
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
    /// 微信服务器发的真二维码图片（不是本地画的链接码）。
    @State private var qrImage: UIImage?
    @State private var qrLoadFailed = false
    /// 轮询代数：refresh() 换 state 时 +1，旧的 poll 循环看到代数变了就退出，
    /// 不让两个循环同时跑。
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

    /// 取微信真二维码：请求 qrconnect 登录页 HTML，正则提
    /// `/connect/qrcode/<ticket>`，再下载该图片。
    /// 该页偶尔会中途断连接（IncompleteRead），HTML 前 16KB 就有 img 标签，
    /// 取页失败最多重试 3 次。取不到返回 nil，界面显示重试按钮。
    private func fetchWeChatQRCode(generation: Int) async -> UIImage? {
        let ticketRegex = try? NSRegularExpression(pattern: "/connect/qrcode/([A-Za-z0-9_-]+)")
        for _ in 0..<3 {
            guard generation == pollGeneration, !didSucceed else { return nil }
            do {
                let (htmlData, _) = try await URLSession.shared.data(from: qrURL)
                guard let html = String(data: htmlData, encoding: .utf8),
                      let regex = ticketRegex,
                      let match = regex.firstMatch(
                        in: html,
                        range: NSRange(html.startIndex..., in: html)
                      ),
                      let ticketRange = Range(match.range(at: 1), in: html)
                else { continue }
                let ticket = String(html[ticketRange])
                guard let imageURL = URL(string: "https://open.weixin.qq.com/connect/qrcode/\(ticket)") else {
                    return nil
                }
                let (imageData, _) = try await URLSession.shared.data(from: imageURL)
                guard generation == pollGeneration, !didSucceed else { return nil }
                return UIImage(data: imageData)
            } catch {
                // 取页失败（常见是 IncompleteRead）：重试。
                continue
            }
        }
        return nil
    }

    private func loadQRCode(generation: Int) async {
        qrImage = nil
        qrLoadFailed = false
        statusText = "正在加载二维码…"
        if let image = await fetchWeChatQRCode(generation: generation) {
            guard generation == pollGeneration, !didSucceed else { return }
            qrImage = image
            statusText = "用微信扫一扫登录"
        } else {
            guard generation == pollGeneration, !didSucceed else { return }
            qrLoadFailed = true
            statusText = "二维码加载失败"
        }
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
                    if let qrImage {
                        Image(uiImage: qrImage)
                            .interpolation(.none)
                            .resizable()
                            .frame(width: 260, height: 260)
                            .cornerRadius(12)
                    } else if qrLoadFailed {
                        VStack(spacing: 12) {
                            Image(systemName: "qrcode.viewfinder")
                                .font(.largeTitle)
                                .foregroundColor(.secondary)
                            Text("二维码加载失败，请点刷新重试")
                                .foregroundColor(.secondary)
                            Button("刷新") {
                                refresh()
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        .frame(width: 260, height: 320)
                    } else {
                        VStack(spacing: 12) {
                            ProgressView()
                            Text("正在加载二维码…")
                                .foregroundColor(.secondary)
                        }
                        .frame(width: 260, height: 320)
                    }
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
                let generation = pollGeneration
                Task { await loadQRCode(generation: generation) }
                await poll(generation: generation)
            }
        }
    }

    /// 轮询 stateLogin：每 2 秒问一次（站方自己的间隔也是 2 秒），
    /// 最多约 115 秒（二维码约 2 分钟过期）。
    private func poll(generation: Int) async {
        let deadline = Date().addingTimeInterval(115)
        while !Task.isCancelled, !didSucceed, generation == pollGeneration, Date() < deadline {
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
        if !didSucceed, generation == pollGeneration {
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
        // 代数 +1：旧的 poll 循环与旧的取码任务看到代数变了就退出，
        // 只留新 state 对应的新 ticket 与新循环在跑。
        pollGeneration += 1
        isExpired = false
        qrLoadFailed = false
        qrImage = nil
        statusText = "正在加载二维码…"
        let generation = pollGeneration
        Task { await loadQRCode(generation: generation) }
        Task { await poll(generation: generation) }
    }
}
