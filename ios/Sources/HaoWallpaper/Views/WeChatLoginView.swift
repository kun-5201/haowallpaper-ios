import SwiftUI

/// 微信扫码登录（v2.1.7，2026-12-02 定：修 v2.1.6 仍报「还是无法识别登录」）:
///
/// v2.1.7 决定性证据（实测）：用户最新截图（05:57）的二维码解出来是票
/// 061mvICk0lRe0w3k，拿它问长轮询返回 `window.wx_errcode=405;window.wx_code='021wVv...';`
/// ——405 已确认，授权码还在；再拿这个码去 GET 站方回调，站方回 HTTP 305
/// 「微信授权请求已处理」——码已经被用掉了（最可能是 App 的长轮询或微信
/// 那边的跳转送的），但 App 还是显示“还没检测到登录”。所以链路断在“登录
/// 已存到站方、App 的 stateLogin 轮询却检不出”这一环，或码送去时用的
/// state 不对。v2.1.6 的双格式解析没修好，说明问题不在返回格式。v2.1.7
/// 改两件：① wxLogin 回调的 GET 改走 makeRequest（Accept + Referer 与
/// stateLogin 一致，不带 token），确保站方正常受理；② 登录页最底部加一
/// 行诊断小字（state 前 8 位、当前票号前 8 位、长轮询最后一次 errcode、
/// stateLogin 最后一次结果），用户截图后能直接定位哪一环断了。
///
/// v2.1.6 唯一没排除的可能：登录成功时 stateLogin 的 `data` 根本不是密文
/// 字串，而已经是明文对象。旧代码只认 `data` 是字串，`data` 是对象就直接
/// 当 pending，永远检不出登录。修法：双格式兼容——`pollLoginState` 与
/// wxLogin 回调的响应解析共用 `HaoAPI.unwrapUser`（密文字串先解密、明文
/// 对象直接拆、顶层自带 token 也认，最多拆 3 层 data）；回调解析出用户
/// 就立即登录，不等 stateLogin 轮询。
///
/// v2.1.5 决定性证据（实测，不是猜测）：用户微信收到两次「登录操作通知」
///（04:21、04:22），微信账号 "kun" 在 haowallpaper.com 上完成了网站登录
/// 授权；用户发来的 App 截图里的二维码解出来是
/// confirm?uuid=031Rrie44NKPkl2h，拿这个票去问长轮询返回
/// `window.wx_errcode=405;window.wx_code='051CLP...';`——405 已确认，授权
/// 码还在、没被用掉。证明 App 的长轮询根本没处理这个 405（处理过会 GET
/// 站方回调把码用掉），App 的 stateLogin 轮询也没检出登录（用户点了「我
/// 已完成登录」也还是“还没检测到登录”）。毛病在 App 侧的“检出”环节，
/// 不在微信授权。v2.1.5 修三处：
/// 1. stateLogin 不带 token 头：站方自己的 stateLogin / wxLogin 调用都写
///    `authMode: 'none'`（BgXiOkwf.js 的 Rt/zt），即不带 token；App 之前
///    带 `token: ack_...` 请求头，站方就不返回登录数据。
/// 2. 「重新获取」不再换 state：整个登录页会话里 state 保持同一个。之前
///    换 state 的做法会让用户相册里已保存的旧码失效——旧码的授权挂到旧
///    state 上，App 却在轮询新 state，永远对不上。
/// 3. 长轮询多票并行：本会话里用过的每张票都各跑一个长轮询（新票取到就起
///    一个，旧票的也继续跑，直到它返回 402 过期或 405 确认才停）。任何一
///    张票返回 405，就拿它的 wx_code 立即 GET 站方回调，即使用户扫的是
///    相册里旧码，App 也能自己把登录做完。
///
/// 其余沿用 v2.1.4：二维码必须是微信服务器发的真二维码（不要本地画码）；
/// App 自己跑长轮询（出错/超时重试不停，票过期自动换码）；「保存二维码」
/// 按钮 + 四步相册扫码指引；手动「我已完成登录」补查按钮。
///
/// 登录成功后自动关掉本页，调用方继续干它刚才要干的事
///（比如详情页点下载原图：登录成功后直接接着下载原图）。
struct WeChatLoginView: View {
    @EnvironmentObject private var authStore: AuthStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    /// 登录成功后调用（此时 AuthStore 已经存好 token）。
    var onSuccess: () -> Void = {}

    /// 本会话唯一的 state：登录页一打开就生成，整个会话里永不换。
    /// 必须是 @State（不能是 let，否则父视图重建时会重新生成一个新值）。
    /// 「重新获取」只换二维码、不换 state——之前换 state 的做法会让用户
    /// 相册里已保存的旧码失效：旧码的授权挂到旧 state 上，App 却在轮询
    /// 新 state，永远对不上（2026-12-02 用户实报的「还是无法登录」就是
    /// 这样丢的：微信已授权、码也没被用掉，App 却检不出登录）。
    @State private var state: String = UUID().uuidString
        .replacingOccurrences(of: "-", with: "").lowercased()
    @State private var statusText = "正在加载二维码…"
    @State private var didSucceed = false
    /// 微信服务器发的真二维码图片（不是本地画的链接码）。
    @State private var qrImage: UIImage?
    @State private var qrLoadFailed = false
    /// 轮询代数：refresh() 时 +1，旧的 poll 循环、旧的取码任务与旧的
    /// 长轮询看到代数变了就退出，只留新代数的循环在跑。state 不随代数换。
    @State private var pollGeneration = 0
    /// 诊断小字（v2.1.7）：只显示前 8 位和轮询状态，不显示完整 state、
    /// 票号、code、token。用户截图后能直接看到 App 眼里的 state、票号
    /// 和轮询结果，定位到底哪一环断了。
    /// diagTicket：当前显示的那张码的票号（longPollSession 里赋值）。
    @State private var diagTicket = ""
    /// diagLongPoll：长轮询最后一次结果（errcode 数字 / 网络错 / 解析失败）。
    @State private var diagLongPoll = "未开始"
    /// diagStateLogin：stateLogin 最后一次结果（200 有 token / 200 无 token /
    /// 305 / 429 / 网络错 / 出错）。
    @State private var diagStateLogin = "未开始"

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

    /// 一张票的长轮询结果：票过期要换码重跑，其余情况本轮结束。
    /// expired 带上票号，会话层靠它判断过期的是不是当前显示的那张码。
    private enum LongPollResult {
        /// 402 票过期：重新取票换二维码，state 不变，继续跑。
        case expired(ticket: String)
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
    /// 500 → 200 毫秒后重试；405 已确认 → `wx_code` 就是授权码，立即
    /// 调 `HaoAPI.wxLoginCallback`（v2.1.7：走 makeRequest，带 Accept +
    /// Referer、不带 token）把 code 送去站方（站方收到这个 GET 才把登录
    /// 结果挂到 state 上），拿回响应解析（密文或明文两种都认）：解析出带
    /// token 的用户就立即登录，不等 stateLogin 轮询；解析不出才继续等轮询。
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
                diagLongPoll = "网络错"
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                continue
            }
            guard let text,
                  let errRegex = errcodeRegex,
                  let match = errRegex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let codeRange = Range(match.range(at: 1), in: text),
                  let errcode = Int(text[codeRange])
            else {
                diagLongPoll = "解析失败"
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                continue
            }
            diagLongPoll = "\(errcode)"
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
                return .expired(ticket: ticket)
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
                    // v2.1.7：回调走 HaoAPI.wxLoginCallback（带 Accept +
                    // Referer、不带 token 的 makeRequest），不再裸 GET。
                    // 解析出带 token 的用户就立即登录，不等 stateLogin
                    // 轮询；解析不出才继续等轮询。
                    if let user = await HaoAPI.wxLoginCallback(code: code, state: state) {
                        authStore.apply(user)
                        succeed()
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

    /// 取码 + 长轮询会话（多票并行）：每取到一张票就起一个长轮询，旧票
    /// 的也继续跑，直到它自己返回 402 过期或 405 确认才停。任何一张票
    /// 返回 405，就拿它的 wx_code 立即 GET 站方回调——即使用户扫的是
    /// 相册里保存的旧码，App 也能自己把登录做完，不用只指望微信那边
    /// 的跳转。只有当前显示的那张码过期时才取新票换显示；旧票过期不
    /// 用管（它自己的轮询已经结束）。取码失败等 2 秒再试，不停。
    /// 与 stateLogin 轮询同时跑，先成功者赢。
    private func longPollSession(generation: Int) async {
        await withTaskGroup(of: LongPollResult.self) { group in
            // 当前屏幕上显示的那张码的票号。
            var displayedTicket: String? = nil
            if let ticket = await loadQRCode(generation: generation) {
                displayedTicket = ticket
                diagTicket = ticket
                group.addTask { await self.longPoll(generation: generation, ticket: ticket) }
            }
            while generation == pollGeneration, !didSucceed {
                guard let result = await group.next() else {
                    // 组里没有在跑的长轮询（比如首次取码失败）：等 2 秒
                    // 再取一张，不停。
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    if let ticket = await loadQRCode(generation: generation) {
                        displayedTicket = ticket
                        diagTicket = ticket
                        group.addTask { await self.longPoll(generation: generation, ticket: ticket) }
                    }
                    continue
                }
                switch result {
                case .expired(let ticket):
                    // 只有显示中的那张码过期才换显示；旧票过期不用管。
                    guard ticket == displayedTicket else { break }
                    var newTicket: String? = nil
                    for _ in 0..<3 {
                        guard generation == pollGeneration, !didSucceed else { break }
                        newTicket = await loadQRCode(generation: generation)
                        if newTicket != nil { break }
                        try? await Task.sleep(nanoseconds: 2_000_000_000)
                    }
                    if let newTicket {
                        displayedTicket = newTicket
                        diagTicket = newTicket
                        group.addTask { await self.longPoll(generation: generation, ticket: newTicket) }
                        if generation == pollGeneration, !didSucceed {
                            statusText = "二维码已过期，已换一张新的"
                        }
                    }
                case .done:
                    return
                }
            }
            group.cancelAll()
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
                            statusText = "还没检测到登录：请确认已在微信里点过确认授权，或点「重新获取」换一张新的二维码再试"
                        }
                    }
                }
                .buttonStyle(.bordered)

                Spacer()

                // 诊断小字（v2.1.7）：只显示前 8 位和轮询状态，不显示完整
                // state、票号、code、token。用户截图后能直接看到 App 眼里
                // 的 state、票号和轮询结果，定位到底哪一环断了。
                Text("state \(String(state.prefix(8))) · 票 \(diagTicket.isEmpty ? "—" : String(diagTicket.prefix(8))) · 长轮询 \(diagLongPoll) · stateLogin \(diagStateLogin)")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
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
    /// 每次结果都记到诊断小字里（diagStateLogin）。
    private func pollOnce(generation: Int) async -> Bool {
        guard !didSucceed, generation == pollGeneration else { return false }
        do {
            switch try await HaoAPI.pollLoginState(state: state) {
            case .loggedIn(let user):
                diagStateLogin = "200 有 token"
                authStore.apply(user)
                succeed()
                return true
            case .pending:
                diagStateLogin = "200 无 token"
                return false
            }
        } catch let error as APIError {
            // 429 站方限流：等久一点再问。
            switch error {
            case .httpStatus(let code):
                diagStateLogin = "\(code)"
                if code == 429 {
                    try? await Task.sleep(nanoseconds: 4_000_000_000)
                }
            case .serverError:
                // pollLoginState 只在 status==305 时抛 serverError。
                diagStateLogin = "305"
            case .network:
                diagStateLogin = "网络错"
            default:
                diagStateLogin = "出错"
            }
            // 其他失败（网络抖动、服务端没准备好）都当作还没登录，继续问。
            return false
        } catch {
            // 同上，继续问。
            diagStateLogin = "网络错"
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

    /// 只重新取票换二维码 + 重启两个轮询，state 不换。
    /// state 是本会话唯一的，换了它，用户相册里已保存的旧码就失效了
    ///（旧码的授权挂到旧 state 上，App 却在轮询新 state，永远对不上）。
    private func refresh() {
        // 代数 +1：旧的 poll 循环、旧的取码任务与旧的长轮询看到代数变了
        // 就退出，只留新代数的新 ticket 与新循环在跑。state 不变。
        pollGeneration += 1
        qrImage = nil
        qrLoadFailed = false
        diagTicket = ""
        statusText = "正在加载二维码…"
        let generation = pollGeneration
        Task { await longPollSession(generation: generation) }
        Task { await poll(generation: generation) }
    }
}
