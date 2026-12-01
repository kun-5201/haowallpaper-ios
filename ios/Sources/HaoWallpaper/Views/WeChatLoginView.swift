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
/// 光有二维码还不够（v2.1.1 缺的就是这一步，2026-12-02 用户仍报无法登录）：
/// qrconnect 页里的 JS 会长轮询微信
/// `long.open.weixin.qq.com/connect/l/qrconnect?uuid=<ticket>`，
/// 用户在微信里点确认后，长轮询返回确认 + 授权码，页面的 JS 再跳转到
/// `redirect_uri?code=...&state=...`，站方收到这个 GET 才把登录结果挂到
/// state 上，App 的 stateLogin 轮询才能拿到。App 必须自己跑这个长轮询，
/// 拿到 wx_code 后立即 GET 站方回调
/// `https://haowallpaper.com/link/app/appUser/wxLogin?code=...&state=...`；
/// 登录本身仍以 stateLogin 轮询结果为准，不解析回调的返回去登录。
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
    /// `/connect/qrcode/<ticket>`，再下载该图片。返回图片与 ticket——
    /// ticket 还要交给长轮询用（long.open.weixin.qq.com 的 uuid 参数）。
    /// 该页偶尔会中途断连接（IncompleteRead），HTML 前 16KB 就有 img 标签，
    /// 取页失败最多重试 3 次。取不到返回 nil，界面显示重试按钮。
    private func fetchWeChatQRCode(generation: Int) async -> (image: UIImage, ticket: String)? {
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
                guard let image = UIImage(data: imageData) else { return nil }
                return (image, ticket)
            } catch {
                // 取页失败（常见是 IncompleteRead）：重试。
                continue
            }
        }
        return nil
    }

    private func loadQRCode(generation: Int) async -> String? {
        qrImage = nil
        qrLoadFailed = false
        statusText = "正在加载二维码…"
        if let result = await fetchWeChatQRCode(generation: generation) {
            guard generation == pollGeneration, !didSucceed else { return nil }
            qrImage = result.image
            statusText = "用微信扫一扫登录"
            return result.ticket
        } else {
            guard generation == pollGeneration, !didSucceed else { return nil }
            qrLoadFailed = true
            statusText = "二维码加载失败"
            return nil
        }
    }

    /// 微信扫码确认长轮询（照搬 qrconnect 页 JS 的逻辑）：
    /// `GET https://long.open.weixin.qq.com/connect/l/qrconnect?uuid=<ticket>`，
    /// 每次请求超时 35 秒（页里是 30 秒）；后续轮询带 `&last=<上一次的 errcode>`
    ///（408 之后那次不带，其余带）。响应是 JS 片段，如
    /// `window.wx_errcode=408;window.wx_code='';`。
    /// 408 未扫 → 2 秒后继续；404 已扫未确认 → 显示「扫描成功，在微信中轻触
    /// 允许即可登录」，0.1 秒后继续；403 用户取消 → 显示「你已取消此次登录」，
    /// 2 秒后继续；402 二维码过期 → 按现有过期处理；500 → 200 毫秒后重试；
    /// 405 已确认 → `wx_code` 就是授权码，立即 GET 站方回调
    /// `https://haowallpaper.com/link/app/appUser/wxLogin?code=...&state=...`
    ///（站方收到这个 GET 才把登录结果挂到 state 上），然后等 stateLogin
    /// 轮询拿到用户即登录成功。
    private func longPoll(generation: Int, ticket: String, deadline: Date) async {
        let errcodeRegex = try? NSRegularExpression(pattern: "window\\.wx_errcode=(\\d+)")
        let codeRegex = try? NSRegularExpression(pattern: "window\\.wx_code='([^']*)'")
        // 上一次的 errcode：408 之后那次不带，其余带。
        var lastErrcode: Int? = nil
        while !Task.isCancelled, !didSucceed, generation == pollGeneration, Date() < deadline {
            var components = URLComponents(string: "https://long.open.weixin.qq.com/connect/l/qrconnect")!
            var items = [URLQueryItem(name: "uuid", value: ticket)]
            if let last = lastErrcode {
                items.append(URLQueryItem(name: "last", value: String(last)))
            }
            components.queryItems = items
            guard let url = components.url else { return }
            var request = URLRequest(url: url)
            request.timeoutInterval = 35
            let text: String?
            do {
                let (data, _) = try await URLSession.shared.data(for: request)
                text = String(data: data, encoding: .utf8)
            } catch {
                // 超时/断网：歇一下再问。
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                continue
            }
            guard let text,
                  let errRegex = errcodeRegex,
                  let match = errRegex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let codeRange = Range(match.range(at: 1), in: text),
                  let errcode = Int(text[codeRange])
            else {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                continue
            }
            switch errcode {
            case 408:
                // 未扫：2 秒后继续；下一次不带 last。
                lastErrcode = nil
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            case 404:
                // 已扫未确认。
                statusText = "扫描成功，在微信中轻触允许即可登录"
                lastErrcode = 404
                try? await Task.sleep(nanoseconds: 100_000_000)
            case 403:
                // 用户取消。
                statusText = "你已取消此次登录"
                lastErrcode = 403
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            case 402:
                // 二维码过期：按现有过期处理。
                isExpired = true
                statusText = "二维码已过期"
                return
            case 500:
                // 服务端错误：200 毫秒后重试（last 保持原值）。
                try? await Task.sleep(nanoseconds: 200_000_000)
            case 405:
                // 已确认：wx_code 就是授权码。
                var code = ""
                if let codeRegex,
                   let codeMatch = codeRegex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                   let wxCodeRange = Range(codeMatch.range(at: 1), in: text) {
                    code = String(text[wxCodeRange])
                }
                if !code.isEmpty {
                    statusText = "已确认，正在登录…"
                    var callback = URLComponents(string: "https://haowallpaper.com/link/app/appUser/wxLogin")!
                    callback.queryItems = [
                        URLQueryItem(name: "code", value: code),
                        URLQueryItem(name: "state", value: state),
                    ]
                    if let callbackURL = callback.url {
                        // 只管把 code 送到站方；登录本身以 stateLogin 轮询为准，
                        // 不解析这个 GET 的返回。
                        _ = try? await URLSession.shared.data(from: callbackURL)
                    }
                }
                return
            default:
                lastErrcode = errcode
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }

    /// 启动取码 + 长轮询：二维码取到后拿 ticket 跑长轮询。
    /// 与 stateLogin 轮询同时跑，先成功者赢。
    private func startLongPollSession(generation: Int, deadline: Date) {
        Task {
            if let ticket = await loadQRCode(generation: generation) {
                await longPoll(generation: generation, ticket: ticket, deadline: deadline)
            }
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
                // 两个循环共用同一个 115 秒过期 deadline 与同一个 generation。
                let deadline = Date().addingTimeInterval(115)
                startLongPollSession(generation: generation, deadline: deadline)
                await poll(generation: generation, deadline: deadline)
            }
        }
    }

    /// 轮询 stateLogin：每 2 秒问一次（站方自己的间隔也是 2 秒），
    /// deadline 由调用方传入（与长轮询共用同一个 115 秒过期点，
    /// 二维码约 2 分钟过期）。
    private func poll(generation: Int, deadline: Date) async {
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
        // 代数 +1：旧的 poll 循环、旧的取码任务与旧的长轮询看到代数变了
        // 就退出，只留新 state 对应的新 ticket 与新循环在跑。
        pollGeneration += 1
        isExpired = false
        qrLoadFailed = false
        qrImage = nil
        statusText = "正在加载二维码…"
        let generation = pollGeneration
        let deadline = Date().addingTimeInterval(115)
        startLongPollSession(generation: generation, deadline: deadline)
        Task { await poll(generation: generation, deadline: deadline) }
    }
}
