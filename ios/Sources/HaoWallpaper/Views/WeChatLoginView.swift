import SwiftUI

/// 微信扫码登录（v2.1.4，2026-12-02 定：回到 App 内二维码 + App 自己跑长轮询）：
///
/// v2.1.3 的 Safari 路是死胡同（用户实报「扫码登录不显示」「只停留在二维码
/// 扫码页面」，实测确认）：站方 JS 自己写着「移动端可能扫码不便，建议电脑端
/// 使用」；微信那个二维码页的长轮询出错（error 回调）或票过期（402）后就
/// 停了、不再轮询，页面永远停在二维码上；oauth2/authorize 那条路对站方
/// 这个网站应用 appid 也不通（返回的只是「请在微信客户端打开链接」的空壳页）。
/// 单台手机上 Safari 二维码走不通，不要再修它了。
///
/// 所以回到 v2.1.1 + v2.1.2 那套 App 内流程，再补两处：
/// 1. 二维码必须是微信服务器发的真二维码：App 请求 qrconnect 登录页 HTML，
///    从里面取 `/connect/qrcode/<ticket>`，再下载那张图片显示。不要本地
///    CIQRCodeGenerator 画码（v2.1.0 的教训：扫出来只是打开一个网页）。
/// 2. App 自己跑长轮询（照搬 qrconnect 页 JS 的逻辑）：拿到 wx_code 后立即
///    GET 站方回调，站方收到才把登录结果挂到 state 上，App 的 stateLogin
///    轮询才能拿到。关键：长轮询网络出错/超时也要重试继续跑，不要停
///    （微信自己的页面就是出错就停，才卡住的）；票过期（402）自动重新取票
///    换二维码，state 不变，继续跑。
/// 3. 加「保存二维码」按钮：把码存到相册，用户在微信扫一扫里从相册选码扫，
///    不用第二台设备。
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
    @State private var statusText = "正在加载二维码…"
    @State private var didSucceed = false
    /// 微信服务器发的真二维码图片（不是本地画的链接码）。
    @State private var qrImage: UIImage?
    @State private var qrLoadFailed = false
    /// 轮询代数：refresh() 换 state 时 +1，旧的 poll 循环、旧的取码任务与
    /// 旧的长轮询看到代数变了就退出，只留新 state 对应的新循环在跑。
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

    /// 长轮询一轮的结果：票过期要换码重跑，其余情况本轮结束。
    private enum LongPollResult {
        /// 402 票过期：重新取票换二维码，state 不变，继续跑。
        case expired
        /// 405 已确认（code 已送站方）或循环已无须继续。
        case done
    }

    /// 微信扫码确认长轮询（照搬 qrconnect 页 JS 的逻辑）：
    /// `GET https://long.open.weixin.qq.com/connect/l/qrconnect?uuid=<ticket>`，
    /// 每次请求超时 35 秒（页里是 30 秒）；后续轮询带 `&last=<上一次的 errcode>`
    ///（408 之后那次不带，其余带）。响应是 JS 片段，如
    /// `window.wx_errcode=408;window.wx_code='';`。
    /// 408 未扫 → 2 秒后继续；404 已扫未确认 → 显示「扫描成功，在微信中轻触
    /// 允许即可登录」，0.1 秒后继续；403 用户取消 → 显示「你已取消此次登录」，
    /// 2 秒后继续；402 二维码过期 → 返回 .expired（调用方换码重跑）；
    /// 500 → 200 毫秒后重试；405 已确认 → `wx_code` 就是授权码，立即 GET
    /// 站方回调 `https://haowallpaper.com/link/app/appUser/wxLogin?code=...&state=...`
    ///（站方收到这个 GET 才把登录结果挂到 state 上），然后等 stateLogin
    /// 轮询拿到用户即登录成功。
    /// 网络出错/超时/响应解析失败都重试继续跑，不要停——微信自己的页面
    /// 就是出错就停，才会永远卡在二维码上。
    private func longPoll(generation: Int, ticket: String) async -> LongPollResult {
        let errcodeRegex = try? NSRegularExpression(pattern: "window\\.wx_errcode=(\\d+)")
        let codeRegex = try? NSRegularExpression(pattern: "window\\.wx_code='([^']*)'")
        // 上一次的 errcode：408 之后那次不带，其余带。
        var lastErrcode: Int? = nil
        while !Task.isCancelled, !didSucceed, generation == pollGeneration {
            var components = URLComponents(string: "https://long.open.weixin.qq.com/connect/l/qrconnect")!
            var items = [URLQueryItem(name: "uuid", value: ticket)]
            if let last = lastErrcode {
                items.append(URLQueryItem(name: "last", value: String(last)))
            }
            components.queryItems = items
            guard let url = components.url else { return .done }
            var request = URLRequest(url: url)
            request.timeoutInterval = 35
            let text: String?
            do {
                let (data, _) = try await URLSession.shared.data(for: request)
                text = String(data: data, encoding: .utf8)
            } catch {
                // 超时/断网：歇一下再问，不要停。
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
                // 二维码过期：调用方重新取票换二维码，state 不变。
                return .expired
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
                return .done
            default:
                lastErrcode = errcode
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
        return .done
    }

    /// 取码 + 长轮询会话：二维码取到后拿 ticket 跑长轮询；票过期（402）
    /// 自动重新取票换二维码，state 不变，继续跑。取码失败也等 2 秒再试，
    /// 不停。与 stateLogin 轮询同时跑，先成功者赢。
    private func longPollSession(generation: Int) async {
        var ticket = await loadQRCode(generation: generation)
        while generation == pollGeneration, !didSucceed {
            guard let current = ticket else {
                // 取码失败：等 2 秒再试，不停。
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                ticket = await loadQRCode(generation: generation)
                continue
            }
            switch await longPoll(generation: generation, ticket: current) {
            case .expired:
                ticket = await loadQRCode(generation: generation)
                if ticket != nil, generation == pollGeneration, !didSucceed {
                    statusText = "二维码已过期，已换一张新的"
                }
            case .done:
                return
            }
        }
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 16) {
                Text("微信扫码登录")
                    .font(.headline)
                    .padding(.top, 8)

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

                VStack(alignment: .leading, spacing: 6) {
                    Text("1. 点「保存二维码」把码存到相册；")
                    Text("2. 打开微信 → 扫一扫 → 右下角相册 → 选这张二维码；")
                    Text("3. 在微信里点确认授权；")
                    Text("4. 回到这里，登录自动完成。")
                    Text("二维码过期会自动换一张，不用管。")
                    Text("登录后每天可下载原图 10 次。")
                }
                .font(.caption)
                .foregroundColor(.secondary)
                .padding(.horizontal)

                HStack(spacing: 12) {
                    if let qrImage {
                        Button("保存二维码") {
                            Task {
                                do {
                                    guard let data = qrImage.pngData() else { return }
                                    try await PhotoSaver.saveImageData(data)
                                    statusText = "二维码已保存到相册"
                                } catch {
                                    statusText = (error as? LocalizedError)?.errorDescription ?? "保存失败，请重试"
                                }
                            }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    Button("重新获取") {
                        refresh()
                    }
                    .buttonStyle(.bordered)
                }

                Button("我已完成登录，点这里检查") {
                    let generation = pollGeneration
                    Task {
                        // pollOnce 成功时内部已经走完 succeed 流程；
                        // 没问到才提示用户确认微信里是否真的点了确认授权。
                        if await !pollOnce(generation: generation) {
                            statusText = "还没检测到登录：请确认已在微信里点过确认授权，或点「重新获取」换一个新的再试"
                        }
                    }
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
                let generation = pollGeneration
                // 长轮询与 stateLogin 轮询双循环并行，都用同一个 generation，
                // 都没有过期时间——一直问到成功、取消或刷新为止。
                Task { await longPollSession(generation: generation) }
                await poll(generation: generation)
            }
            .onChange(of: scenePhase) { newPhase in
                // 回到 App 前台时立即再问一次，不等 2 秒节拍。
                guard newPhase == .active, !didSucceed else { return }
                let generation = pollGeneration
                Task { await pollOnce(generation: generation) }
            }
        }
    }

    /// 轮询 stateLogin：每 2 秒问一次（站方自己的间隔也是 2 秒），
    /// 没有过期时间——一直问到成功、取消或刷新为止。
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
        statusText = "登录成功"
        onSuccess()
        dismiss()
    }

    /// 换新 state + 重新取票换二维码 + 重启两个轮询。
    private func refresh() {
        state = UUID().uuidString
            .replacingOccurrences(of: "-", with: "").lowercased()
        // 代数 +1：旧的 poll 循环、旧的取码任务与旧的长轮询看到代数变了
        // 就退出，只留新 state 对应的新 ticket 与新循环在跑。
        pollGeneration += 1
        qrImage = nil
        qrLoadFailed = false
        statusText = "正在加载二维码…"
        let generation = pollGeneration
        Task { await longPollSession(generation: generation) }
        Task { await poll(generation: generation) }
    }
}
