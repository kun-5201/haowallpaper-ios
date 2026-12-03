# 哲风壁纸 HaoWallpaper

haowallpaper.com 的非官方第三方 iOS 客户端（SwiftUI，iOS 16.2+）。
只做浏览、搜索、收藏和预览图保存；登录后可在 App 内下载原图 4K。

## v2.1.16（2026-12-04，浏览记录 + 返回停在原位置；含 2.1.15 全部改动，只发这一个包）

- **用户要求**：新增浏览记录；点进照片/壁纸再返回，要停在点进去的那张壁纸页面，而不是回第一页。2.1.15 的构建中途被用户叫停、没有发，改动并进这一版一次出包。
- **根因（返回回第一页）**：`WallpaperListView` 根视图上的 `.task { runLoad(reset: true) }` 在每次出现时都会重跑，从详情页返回时又触发一次，把列表重置回第 1 页、滚动位置也丢了。
- **改了什么**：
  - `WallpaperListView.swift`：加 `hasLoaded` 标志，只第一次出现时加载，返回时不再重置；点卡片时记下那张的 wtId，返回时用 `ScrollViewReader` 滚回它（居中）；换排序/筛选/跳页/下拉刷新时清掉返回位置。
  - 新增 `HistoryStore.swift`（UserDefaults `hao.history.v1`，倒序、去重、最多 100 条）+ `HistoryView.swift`（我的页进，3 列网格，点卡片进详情，可清空）；`HaoWallpaperApp.swift` 注入 `HistoryStore`；`DetailView.swift` 进页就 `history.record(item)`（列表、搜索、收藏、相似推荐进详情都记）；`ProfileView.swift`「我的」页加「浏览记录」一行（带张数）。
  - 含 2.1.15 全部改动：人机验证后台静默自动完成（`APIClient.autoVerifyHumanCheck`，3004 时自动验证一次后重试下载，不弹验证页；`AltchaView.swift` 已删）。
  - 翻页栏（用户 2026-12-04 07:26 截图 + 效果图确认）：底部「上一页 / 第 X 页 / 下一页」从满宽实色栏改成透明毛玻璃胶囊悬浮条，紧贴在底部 tab 栏上面（底边离屏底 78pt），透过它能看到下面的壁纸；列表底部留白 132pt，最后一行不被悬浮条和 tab 栏盖住。
- **不改的**：登录、下载次数、其他下载逻辑、列表分页与排序。

## v2.1.15（2026-12-04，人机验证改成后台静默自动完成，不再弹验证页；构建后未发，并进 2.1.16）

- **用户要求**：把人机验证关了，点「下载原图」就能直接下载。
- **说明**：3004 是站方服务端强制的，客户端没法真正关掉站方那道检查；能做到的是不让用户看到、不用用户点——下载时站方返回 3004，App 在后台自己拿题、算题、提交验证，通过后直接重试下载。
- **改了什么**：`APIClient.swift` 新增 `autoVerifyHumanCheck()`（拿题 → 本地算 SHA-256 工作量证明，盐原样用 → 用 v2.1.14 已验证的 `{"payload": base64}` 格式提交验证，全程无界面）；`DetailView.swift` 的 `downloadOriginal()` 改成循环重试：3004 时静默自动验证一次，通过就继续下载，只验证一次、失败就提示重试，不再弹验证页；删了 `AltchaView.swift`（验证页）和 `showAltcha` 状态及 sheet。
- **不改的**：`fetchCertifyChallenge`、`verifyCertify`（v2.1.14 的 payload 格式不动）、登录、下载次数用完弹窗、其他下载逻辑。

## v2.1.14（2026-12-04，人机验证提交格式改成站方要的 {"payload": base64}）

- **根因（用户 2026-12-04 07:06 截图 + 实测证实）**：下载原图时站方弹「人机验证」，题目已就绪，点「开始验证」后永远通不过。App 的 `verifyCertify` 直接 POST 原字段 `{algorithm, challenge, number, salt, signature}`，实测站方回 HTTP 400 Bad Request（`{"status":400,"error":"Bad Request","path":"/pc/certify/verify"}`）。站方 JS（VerifyUt 组件）证实站方自己是 `body: JSON.stringify({payload: P.value})`，即把五字段拼成 JSON 再 Base64 编码后提交；实测用这个格式就通（本地算出 number=49438，SHA256(盐+49438) 等于 challenge，盐原样用含 `?expires=...&` 后缀；站方回 HTTP 200 `{"status":200,"msg":"验证成功","type":1,"data":"ok"}`）。题目计算本身没问题，卡在提交格式。
- **改了什么（只改 `APIClient.swift` 的 `verifyCertify`）**：先把五字段拼成紧凑 JSON，再标准 Base64 编码（带 `=` 填充），然后 `postRawJSON(path: "/pc/certify/verify", body: ["payload": base64String])`。返回值判断不动（`verified` Bool / `status` Int==200 或 String=="200"），已能正确读站方返回的验证成功。
- **不改的**：`fetchCertifyChallenge`（拿题）、AltchaView 的算题循环、下载原图里 3004 弹验证的逻辑、登录相关。登录仍需用户真机验证。

## v2.1.13（2026-12-02，登录检测改成 JS 里读 cookie 并解析）

- **根因（用户 21:53 视频证实）**：站方在 WKWebView 里已经是登录状态（顶栏头像都出来了，有 99+ 消息角标），但登录页不自动关、App 的「我的」页和详情页仍显示「需登录」。App 读登录只靠 Swift 侧查 cookie store + document.cookie 再用 Swift 的 JSONSerialization 解析，这条解析链路（URL 解码 + JSONSerialization + 双重编码分支）在真机上就是不可靠，2.1.11 修过一次仍检不出。
- **改了什么（只改 `WeChatLoginView.swift` 的登录检测）**：新增 `readLoginJS`，登录检测在 JS 里全做完——从 `document.cookie` 取 userData，用浏览器自己的 `decodeURIComponent` + `JSON.parse` 解析（跟站方写 cookie 用的同一套），结果是 String 就再 `JSON.parse` 一次（双重编码），只返回 `{token, userName, userImg, userBrief, code}` 五个字段拼成的 JSON 字符串，取不到、解析失败、token 为空都返回空串；Swift 侧只解析这层很薄的单层 JSON，取到 token 就用 `authStore.apply(_:)` 存好、关页。原来的两条 Swift 路径（cookie store + document.cookie 字符串拆分 + `applyUserDataCookie`）保留做兜底，三条路任何一条读到 token 都算登录成功。

## v2.1.12（2026-12-02，自动点登录只有二维码框真的打开才算成功）

- **根因（用户 21:36 两张截图证实）**：v2.1.10 的「自动点站方登录」没生
  效，登录页打开后仍是站方首页壁纸墙，没有弹出二维码框。两个问题：①
  `openLoginJS` 只认 `button[aria-label="微信登录"]`，而站方顶栏登录按钮
  是一个带圆形头像的 button（class 含 `tr-capsule__ava is-login`，上面没
  有「登录」文字），一旦站方改版换标签就找不到；② 更关键的是 Swift 侧
  `maintainLoginModal` 收到 'clicked' 就把 `loginAutoOpened` 置 true、不
  再重试——'clicked' 只表示点了按钮，不代表二维码框真的打开了，如果这次
  点击没把框打开（水合未完成、事件没触发、框渲染慢），App 就永远不再点登
  录，只在二维码刷新分支里空转，登录框永远出不来。
- **改了什么（只改 `WeChatLoginView.swift` 两处）**：① `maintainLoginModal`
  里只有 JS 返回 'open'（二维码框真的在页面上）才把 `loginAutoOpened` 置
  true，'clicked'/'notfound' 都下轮继续试，直到框打开为止；② `openLoginJS`
  选择器放宽、不依赖标签：先看二维码框在不在，任意标签的
  `[aria-label="微信登录"]`，class 含 `tr-capsule__ava` 且含 `is-login`
  的元素（顶栏那个带头像的登录按钮），文本正好是「登录」/「微信登录」的
  button/a/div/span（只点最里层那个，跳过只是包着入口的外层容器）。只点
  可见元素。二维码过期刷新那段不动。
- **不改的**：WKWebView 桌面 UA、每 2 秒查 userData cookie（v2.1.11 的双重
  编码解析已修好）、登录页标题、取消按钮、底部小字。登录仍需用户真机验证。
- 关于只写版本号 2.1.12，不写构建日期、构建号、Commit。

## v2.1.11（2026-12-02，userData cookie 双重编码修解析）

- **根因（用户 15:07 贴的真实 cookie 证实）**：用户在站方其实已经登上了，
  userData cookie 里有完整登录信息（userName king，token、code 都在），但
  App 始终认不出、一直「无法登录」。原因是站方 userData cookie 的值是**双重
  编码**：先 JSON.stringify 再包一层引号转义（整个值是一个 JSON 字符串，不
  是 JSON 对象），再 URL 编码。URL 解码后是
  `"{\"code\":\"...\",\"userName\":\"king\",\"token\":\"...\"}"`，最外层还有
  一对引号、里面引号都带反斜杠。旧 `applyUserDataCookie` 只做一次 URL 解码
  + 一次 JSON 解析，第一次解析得到的是 String，`as? [String: Any]` 转换
  失败、guard 直接返回 false，token 永远存不下来。所以 2.1.8/2.1.9/2.1.10
  的 WKWebView 登录全都卡在这里——站方登上了，App 读不出来。
- **改了什么（只改 `AuthStore.applyUserDataCookie` 一处）**：URL 解码后 JSON
  解析，如果结果是 String，就把这个 String 再当 JSON 解析一次；如果结果
  直接就是字典，就用它。两种都认。取到字典后按原来方式取 token（非空才算
  成功）、userName、userImg、userBrief、code，存好、设 HaoAPI token、persist。
  改完先用用户贴的真实 cookie 值做了解析验证（双重编码、普通 JSON 对象、
  坏值三路都对），token 不写进任何文件、不提交到仓库。
- **不改的**：WKWebView 桌面 UA、加载完自动点站方「登录」、二维码过期自动
  刷新、每 2 秒查 userData cookie 全部保留。登录仍需用户真机验证。
- 关于只写版本号 2.1.11，不写构建日期、构建号、Commit。

## v2.1.10（2026-12-02，登录页自动弹二维码 + 过期自动刷新）

- **根因（用户视频 07:03 证实）**：v2.1.9 的 WKWebView 只打开站方首页，
  站方首页默认不弹登录，用户还得在站方页面里再点一次右上角「登录」才会
  出二维码；用户点登录进来看到的是首页壁纸墙，到不了登录那一步。就算二
  维码出来了，站方二维码从生成起只有约 2 分钟有效（站方 `CKwXNI4h.js` 里
  `M=12e4`，到期置 `qrCodeStatus='expired'`，弹「二维码已过期，请点击刷
  新重新生成」），过期就得手动点刷新。
- **改了什么（只改登录页 WKWebView 两处）**：① 页面加载完成
  （`WKNavigationDelegate` 的 `didFinish`）后注入 JS 自动点站方顶栏
  「登录」，二维码框立刻弹出来；站方是 SPA，水合完成前按钮可能还不存
  在，SwiftUI 侧每 2 秒的轮询会继续试，直到登录框打开为止。找入口按站
  方页面结构、不按写死的 class 名：优先 `aria-label="微信登录"` 的按钮，
  兜底找文本正好是「登录」的按钮/链接，再兜底找文本「微信登录」的按钮；
  登录框已打开（`.wx-login-site` / `.weixin-login-wrap` /
  `#wx-login-container` 存在）就不再重复点。② 轮询时检测到二维码过期
  （「点击刷新」按钮出现）或加载失败（「重新生成」按钮出现）就自动点刷
  新换一张新码；10 秒内只刷一次，防反复点。
- **不改的**：桌面 Safari UA、每 2 秒查 `userData` cookie、登录页标题、
  取消按钮、底部小字全部保留。登录仍需用户真机验证。
- 关于只写版本号 2.1.10，不写构建日期、构建号、Commit。

## v2.1.9（2026-12-02，WKWebView 改桌面 UA）

- **根因（查站方 JS 确认）**：v2.1.8 的 WKWebView 打开站方后，站方弹
  `wechat-guide` 弹窗（Fot5WT6y.js），文案「当前浏览器无法使用微信登录」，
  让用户去微信搜公众号「哲风壁纸」进官网。站方 `l6-GYTQ3.js` 的 `Ja(e)`
  按设备决定登录方式：`inWechat` → oauth；iPad 真 Safari → qrcode；**手机
  （isMobile）→ 一律 `guide`（就是这个弹窗）**；桌面 → qrcode。也就是说站方
  在手机浏览器上根本不给二维码，只给指引弹窗——WKWebView 和 Safari 在手机上
  都一样，都会弹这个。不是 UA 写错了，是站方按“手机”直接给了指引。
- **改了什么（只改登录页 UA 一处）**：登录页 WKWebView 加
  `customUserAgent`，设为桌面 Safari UA（`Mozilla/5.0 (Macintosh; Intel
  Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0
  Safari/605.1.15`），在 `load` 之前设置。站方以为是桌面浏览器，走 `qrcode`
  那一路、显示二维码；站方自己的二维码 + stateLogin 轮询在 WebView 里跑，
  登上后写 `userData` cookie，App 照旧每 2 秒查 cookie 取登录结果。不要用手
  机 UA，不要伪装成微信。
- **不改的**：除 UA 外什么都不动。登录仍需用户真机验证。
- 关于只写版本号 2.1.9，不写构建日期、构建号、Commit。

## v2.1.8（2026-12-02，登录改走站方浏览器流程）

- **为什么换方向（用户要求）**：原生复刻登录 v2.1.1–v2.1.6 六次都失败。
  最后一次实测（06:00）：用户截图二维码的票长轮询返回 405 + 授权码（授权
  确实成功了），拿码去问站方回调返回「微信授权请求已处理」（码已被用掉），
  但 App 的 stateLogin 轮询始终检不出登录。原生链路（取票、长轮询、
  stateLogin）怎么修都不通；站方自己的登录在 Safari 里是通的（站方 JS 自己
  跑 stateLogin 轮询、扫码确认后写 userData cookie）。用户定方向：直接用
  苹果浏览器那套登录，不再自己复刻。
- **改了什么（只动登录）**：`WeChatLoginView` 里的原生二维码 + 长轮询 +
  stateLogin 轮询整套删掉（不再留两套登录）；登录页改成 WKWebView（系统
  浏览器内核，默认 Safari 系 UA，不伪装成微信），打开站方首页，走站方自己
  的登录流程（点登录 → 微信扫码框 → 微信里确认 → 站方自己检出登录、写
  userData cookie）；App 每 2 秒从 WKWebView 的 cookie 里找 userData（先
  查 `WKHTTPCookieStore.getAllCookies()`，再查 `document.cookie` 兜底），
  读到就用现成的 `AuthStore.applyUserDataCookie` 存 token、关页。登录成功后
  的行为不变。登录页 UI：顶部「微信扫码登录」标题 + 取消按钮，中间是
  WKWebView，下面一行小字说明扫码后自动完成；「保存二维码」「重新获取」
  「我已完成登录」这些原生登录按钮全部删掉。
- **不改的**：除登录外的所有功能不动。登录仍需用户真机验证。
- 关于只写版本号 2.1.8，不写构建日期、构建号、Commit。

## v2.1.7（2026-12-02，修 v2.1.6 仍报「还是无法识别登录」）

- **决定性证据（实测）**：用户最新截图（05:57）的二维码解出来是票
  `061mvICk0lRe0w3k`，拿它问长轮询返回 405 + 授权码（码还在）；再拿这个
  码去 GET 站方回调，站方回 HTTP 305「微信授权请求已处理」——码已经被用
  掉了（最可能是 App 的长轮询或微信那边的跳转送的），但 App 还是显示“还
  没检测到登录”。所以链路断在“登录已存到站方、App 的 stateLogin 轮询却检
  不出”这一环，或码送去时用的 state 不对。v2.1.6 的双格式解析没修好，说明
  问题不在返回格式。
- **改了什么（只动登录相关）**：① wxLogin 回调的 GET 改走 makeRequest
  （Accept + Referer 与 stateLogin 一致，**不带 token**，与站方
  `authMode: 'none'` 一致），不再裸 `URLSession.shared.data(from:)`，确保
  站方正常受理这个 GET、把登录挂到 state 上；回调返回仍用 `unwrapUser`
  解析，有 token 就立即登录。② 登录页最底部加一行诊断小字（灰色小字，
  不显眼）：`state 前 8 位 · 票前 8 位 · 长轮询最后一次 errcode ·
  stateLogin 最后一次结果`（如 `305` / `200 无 token` / `200 有 token` /
  `网络错`）。**只显示前 8 位和状态，不显示完整 state、票号、code、token。**
  用途：用户截图后能直接看到 App 眼里的 state、票号和轮询结果，定位到底
  哪一环断了。
- **保留**：stateLogin 不带 token 头；「重新获取」不换 state；长轮询多票
  并行；双格式解析；保存二维码、四步指引、手动补查按钮、票过期自动换码、
  长轮询出错重试、轮询 2 秒 / 429 等 4 秒 / 回前台立即再问。
- **不改的**：不用 WKWebView、SFSafariViewController、ASWebAuthenticationSession，
  不做 UA 伪装，不引入 WebKit，不本地画码；qrURL 参数不变。登录仍需用户真
  机验证。
- 关于只写版本号 2.1.7，不写构建日期、构建号、Commit。

## v2.1.6（2026-12-02，修 v2.1.5 仍报「还是无法登录」）

- **唯一没排除的可能**：登录成功时 stateLogin 的 `data` 可能根本不是密文
  字串，而已经是明文对象（或顶层直接就是用户信息）。旧代码只认 `data` 是
  字串，`data` 是对象就直接当 pending，永远检不出登录；wxLogin 回调的响应
  也完全没解析（直接丢掉）。成功态的响应从来没实测过（只测过未登录态的
  305），所以这是最后一块没验过的拼图。
- **改了什么（只动登录相关）**：① `HaoAPI.unwrapUser(from:)`：把“最多拆
  3 层 data 找带非空 token 的对象”抽成 helper，`pollLoginState` 与 wxLogin
  回调共用；双格式兼容——`data` 是密文字串先解密再拆（解不开也试一把当作
  明文 JSON），`data` 是字典直接拆，顶层自己带 token 也认；解密失败 / 拆
  不到 token 才当 pending。② 长轮询 405 里解析 wxLogin 回调的响应：拿回
  响应用同一个 helper 解析，解析出带 token 的用户就立即 `authStore.apply`
  + `succeed()`，不等 stateLogin 轮询；解析不出才继续等轮询（保持现有
  行为）。回调的 GET 本身不带 token（与 stateLogin 一致）。
- **保留**：stateLogin 不带 token 头；「重新获取」不换 state；长轮询多票
  并行；保存二维码、四步指引、手动补查按钮、票过期自动换码、长轮询出错
  重试、轮询 2 秒 / 429 等 4 秒 / 回前台立即再问。
- **不改的**：不用 WKWebView、SFSafariViewController、ASWebAuthenticationSession，
  不做 UA 伪装，不引入 WebKit，不本地画码；qrURL 参数不变。登录仍需用户真
  机验证。
- 关于只写版本号 2.1.6，不写构建日期、构建号、Commit。

## v2.1.5（2026-12-02，修「还是无法登录」）

- **决定性证据（实测，不是猜测）**：用户微信收到两次「登录操作通知」（04:21、
  04:22），微信账号 "kun" 在 haowallpaper.com 上完成了网站登录授权；用户发
  来的 App 截图里的二维码解出来是 `confirm?uuid=031Rrie44NKPkl2h`，拿这个票
  去问长轮询返回 `window.wx_errcode=405;window.wx_code='051CLP...';`——405 已
  确认，授权码还在、没被用掉。证明 App 的长轮询根本没处理这个 405（处理过
  会 GET 站方回调把码用掉），App 的 stateLogin 轮询也没检出登录（用户点了
  「我已完成登录」也还是“还没检测到登录”）。毛病在 App 侧的“检出”环节，
  不在微信授权。
- **改了什么（只动登录相关）**：① stateLogin 不带 token 头：站方自己的
  stateLogin / wxLogin 调用都写 `authMode: 'none'`（BgXiOkwf.js 的 Rt/zt），
  即不带 token；App 之前带 `token: ack_...` 请求头，站方就不返回登录数据。
  APIClient 的 makeRequest 加 `includeToken` 参数（默认 true，别的不动），
  pollLoginState 走不带 token 的请求。② 「重新获取」不再换 state：整个登录
  页会话里 state 保持同一个；之前换 state 会让用户相册里已保存的旧码失效
  ——旧码的授权挂到旧 state 上，App 却在轮询新 state，永远对不上。
  ③ 长轮询多票并行：本会话里用过的每张票都各跑一个长轮询（TaskGroup，新票
  取到就起一个，旧票的也继续跑，直到它返回 402 过期或 405 确认才停）；任何
  一张票返回 405，就拿它的 wx_code 立即 GET 站方回调，即使用户扫的是相册
  里旧码，App 也能自己把登录做完。保留：保存二维码按钮、四步指引、手动
  「我已完成登录」补查按钮、票过期自动换码、长轮询出错重试、stateLogin
  轮询 2 秒 / 429 等 4 秒 / 回前台立即再问。pollLoginState 的成功解析与站方
  `Mt()` 再核对过一致（最多拆 3 层 data、取带非空 token 的那层）。
- **不改的**：不用 WKWebView、SFSafariViewController、ASWebAuthenticationSession，
  不做 UA 伪装，不引入 WebKit，不本地画码；qrURL 参数不变。登录仍需用户真
  机验证。
- 关于只写版本号 2.1.5，不写构建日期、构建号、Commit。

## v2.1.4（2026-12-02，登录改回 App 内二维码 + 保存二维码）

- **方向变了**：v2.1.3 的 Safari 路是死胡同（用户实报「扫码登录不显示」「只停
  留在二维码扫码页面」）。实测确认：站方 JS 自己写着「移动端可能扫码不便，
  建议电脑端使用」；微信那个二维码页的长轮询出错或票过期（402）后就停了、
  不再轮询，页面永远停在二维码上；oauth2/authorize 那条路对站方这个网站
  应用 appid 也不通（返回的只是「请在微信客户端打开链接」的空壳页）。单台
  手机上 Safari 二维码走不通，SFSafariViewController 整套删掉，不再修它。
- **改了什么（只动登录页）**：回到 App 内二维码 + App 自己跑长轮询（v2.1.1 +
  v2.1.2 那套机制），再补三处：① 票过期自动换码——长轮询 402 时自动重新取
  票换二维码，state 不变，继续跑，提示「二维码已过期，已换一张新的」；
  ② 长轮询网络出错/超时/响应解析失败都重试继续跑，不要停（微信自己的页面
  就是出错就停，才会永远卡在二维码上）；③ 加「保存二维码」按钮（PhotoSaver
  的 add-only 相册授权），把码存到相册，登录页写清步骤：保存二维码 → 微信
  扫一扫 → 右下角相册 → 选这张码 → 微信里点确认授权 → 回到这里自动完成；
  再加「二维码过期会自动换一张，不用管」。保留手动补查按钮「我已完成登录，
  点这里检查」（没问到提示「还没检测到登录：请确认已在微信里点过确认授权，
  或点「重新获取」换一个新的再试」）；「重新获取」换新 state + 重新取票换
  二维码 + 重启两个轮询。长轮询与 stateLogin 轮询双循环并行，都用 generation
  计数，都没有过期时间。
- **不改的**：qrURL 参数不变；轮询间隔 2 秒、429 等 4 秒、回前台立即再问，
  都不变；不用 WKWebView、ASWebAuthenticationSession，不做 UA 伪装，不引入
  WebKit；不要本地 CIQRCodeGenerator 画码。登录仍需用户真机验证。
- 关于只写版本号 2.1.4，不写构建日期、构建号、Commit。

## v2.1.3（2026-12-02，登录改走系统 Safari）

- **改法**：App 内二维码那套三版都失败了，全部砍掉（删二维码显示、删长轮询、
  删 ShareLink「发到其他设备扫码」与「复制链接」）。登录页改成大按钮「在 Safari 中
  登录」，点一下用 SFSafariViewController（SafariServices 的苹果浏览器）在 App 内
  弹出 Safari 界面显示登录页，不跳出 App、不跳去微信；轮询成功时先把 Safari 界面
  关掉再存 token、关登录页；用户在 Safari 界面里点完成/关闭后回到登录页，轮询继续跑，
  再点按钮可重新弹出（state 不变，不用刷新）。
  不用 WKWebView、ASWebAuthenticationSession，不做 UA 伪装，不跳去 Safari 应用。
- **依据（已实测）**：网站自己的登录在 Safari 里是通的——qrconnect 页在浏览器里加载后，
  页面的 JS 自己跑长轮询、用户确认后自己跳转到站方回调，站方把登录结果挂到 state 上；
  App 内跑同一套逻辑三版都失败。UA 伪装也已实测无效：qrconnect 页用 MicroMessenger UA
  请求，返回的页面与普通浏览器一模一样（43,822 字节）。stateLogin 轮询本身没问题
  （未扫时服务端返回 HTTP 305 纯文本「微信授权登录失效，请重新扫码登录」，当 pending 继续
  问是对的；登录后返回 200 信封 + 加密 data，Mt 式拆 3 层取 token 的逻辑与站方一致，不动）。
- **轮询改动**：不要 115 秒过期——Safari 里用户操作可能超过 2 分钟，二维码过期后用户可
  在 Safari 里自己刷新（state 不变），所以一直问到成功或用户取消/刷新为止；轮询间隔仍
  2 秒、429 仍等 4 秒；App 回到前台时立即再问一次，不等 2 秒节拍。登录仍需用户真机验证。
- 关于只写版本号 2.1.3，不写构建日期、构建号、Commit。

## v2.1.2（2026-12-02，修扫码登录长轮询）

- **根因（已实测证实）**：微信登录码的传递不是扫码就自动完成的。qrconnect 页里
  的 JS 会长轮询微信 `https://long.open.weixin.qq.com/connect/l/qrconnect?uuid=<ticket>`，
  用户在微信里点确认后，长轮询返回确认 + 授权码，页面的 JS 再跳转到
  `redirect_uri?code=...&state=...`，站方收到这个 GET 才把登录结果挂到 state 上，
  App 的 stateLogin 轮询才能拿到。v2.1.1 只取了二维码图片显示，从没跑过这个长轮询——
  所以用户扫了、确认了，站方却永远收不到 code，App 轮询 stateLogin 永远是 305，
  只能等过期（用户 2026-12-02 实报「还是无法登录」）。二维码和 token 解析都没问题。
- **长轮询修法（照搬 qrconnect 页 JS 的逻辑）**：`GET /connect/l/qrconnect?uuid=<ticket>`，
  每次请求超时 35 秒（页里是 30 秒）；后续轮询带 `&last=<上一次的 errcode>`（408 之后
  那次不带，其余带）。响应是 JS 片段 `window.wx_errcode=408;window.wx_code='';`，正则提
  errcode 与 wx_code：408 未扫 → 2 秒后继续；404 已扫未确认 → 界面显示「扫描成功，在微信
  中轻触允许即可登录」，0.1 秒后继续；403 用户取消 → 显示「你已取消此次登录」，2 秒后继续；
  402 二维码过期 → 按现有过期处理；500 → 200 毫秒后重试；405 已确认 → wx_code 就是授权码，
  立即 GET `https://haowallpaper.com/link/app/appUser/wxLogin?code=<wx_code>&state=<本次 state>`
 （code 与 state 正常做 URL 编码；这一步就是站方存登录的那一步，之前一直缺的就是它），
  然后等现有的 stateLogin 轮询拿到用户即登录成功（不解析这个 GET 的返回去登录，一切以
  stateLogin 轮询结果为准）。长轮询与 stateLogin 轮询同时跑，先成功者赢；两个循环共用
  同一个 115 秒过期 deadline 与同一个 generation 计数（refresh 换 state 时两个都停掉重开）。
- 其余登录逻辑不动（二维码仍取微信真码、token 解析仍按 v2.1.1 的修法、ShareLink 与复制
  链接保留）。登录仍需用户真机验证（扫码确认后 App 是否读到 token 并保持登录态）。
- 关于只写版本号 2.1.2，不写构建日期、构建号、Commit。

## v2.1.1（2026-12-02，修扫码登录与头像裁剪）

- **登录二维码：不再本地画码，显示微信服务器发的真二维码（根因已实测证实）**：
  之前用 CoreImage 把 qrconnect 链接画成二维码，扫它只会在微信里打开一个网页，
  网页里还有一个真的二维码——所以微信说无法识别，根本登不上（用户 2026-12-02 实报
  「扫码登录无法识别」）。现在 App 请求 qrconnect 登录页 HTML（已实测返回 200，
  含 `<img class="js_qrcode_img web_qrcode_img" src="/connect/qrcode/<ticket>">`），
  正则提 ticket，再下载 `GET /connect/qrcode/<ticket>` 的图片显示（实测返回 200 的
  470×470 JPEG，约 46KB）。该页偶尔中途断连接（IncompleteRead），取页失败最多重试 3 次；
  取不到显示重试按钮。CoreImage 本地画码的代码已删。「发到其他设备扫码」ShareLink 与
  「复制链接」保留不动（链接本身没错，在别的设备上打开会显示同一 state 的真二维码）。
  刷新按钮重新取新 state 对应的新 ticket，不复用旧 ticket。
- **轮询拿 token 的 bug（代码级已确认）**：`pollLoginState` 找到 token 后用 JSONDecoder
  解最外层解密 JSON，而 LoginUserData 全字段 Optional，解最外层永远成功；用户信息嵌在
  `data` 里一层时解出来 token 是 nil，`authStore.apply` 因 token 为空直接返回不保存，
  但 `succeed()` 照样关页面显示登录成功——用户看到成功了其实没登录上（用户 2026-12-02
  实报「登录了不成功」）。现在找到 token 的那一层 dict 直接手动拼 LoginUserData，
  JSONDecoder 路径已删。其余轮询逻辑不动（305 当 pending 继续问、429 等 4 秒、115 秒过期）。
- **轮询泄漏**：`refresh()` 换 state 后旧 poll 循环还在跑；现在加 generation 计数，
  旧循环与旧取码任务检测到代数变了就退出，不让两个循环同时跑。
- **头像裁剪拖不动（代码级已确认）**：`clampedOffset` 用
  `(cropSize * scale - cropSize) / 2` 做两个轴的位移上限，默认倍率 1 时上限是 0，
  拖动完全没反应，哪怕图片是非正方形、框外有可拖的余量（用户 2026-12-02 实报
  「头像也无法裁剪」）。现在按显示尺寸分轴算上限：total = (cropSize / min(图宽, 图高))
  * displayedScale；dispWidth = 图宽 * total，dispHeight = 图高 * total；
  maxOffsetX = max(0, (dispWidth - cropSize) / 2)，maxOffsetY 同理；drag 的 onEnded 里
  钳制用 displayedScale。另：裁剪页去掉外层 ScrollView（竖向拖动会被 ScrollView 抢走；
  内容约 600pt，正常手机不用滚动）。
- 登录仍需用户真机验证（扫码后 App 是否读到 token 并保持登录态）。
- 关于只写版本号 2.1.1，不写构建日期、构建号、Commit。

## v2.1.0（2026-12-01，网站功能一比一复刻 + 修 400）

- **修 400（根因已实测证实）**：Base64 密文里的 `+` 若原样出现在 `data` 参数里，
  站方按 form 语义把 `+` 当空格，密文损坏，返回 HTTP 400「壁纸分页参数不正确」。
  `URLComponents` + `URLQueryItem` 不会编码 `+`，所以翻页/搜索/分类/社区动不动就 400，
  重试发的是同一份密文所以一直 400，不是限流。现在全部手动拼 percentEncodedQuery，
  只放过字母数字（`+`/`/`/`=` 全编成 %2B/%2F/%3D）；非 200 时把响应体里的 envelope msg
  读出来放进错误里，以后再报 400 能直接看到站方原话。
- **详情页真数据**：`getWallpaperDetails` 一次返回真实作者（名/头像/简介/粉丝数/关注态，
  点名进他人主页）、相似推荐（28 条）、相关标签、所属板块（ofWallpaper）。
- **社区**：分享用户榜、热榜分数（主/副指标）、帖子列表页（排序随机/最新/新帖/热帖、
  类型分享/日常/求助、关注流、帖子搜索 selSearchList）、板块订阅（follow/unfollow/viewer/me/seen）、
  板块帖子列表；2000 页封顶提示（响应 capped 字段）。
- **写操作**：壁纸发评论/回复/点赞、帖子发评论/回复、帖子点赞/收藏、评论置顶/删除/举报
  （getReportType）、兑换码（convert，明文不加密）、发帖（日常/求助，分享帖站方暂时发不了，
  标题 5–25 字、草稿存本地、发帖前查 getUserPostsData 的社区限制状态）、上传发布壁纸
  （uploadWallpaper multipart）、以图搜图（pictureSearch 拿 key 后检索）。
- **通知 / 任务 / 投稿**：消息通知页 6 个 tab（评论/点赞/粉丝/帮助/我的通知/系统公告，
  lookNtfy 标记已读）；任务中心完整版（真实字段 title/description/rewardAmount+rewardType/
  acceptanceStatus，三 tab 活动列表/待领取/领取记录，acceptTask/claim 加密裸数字）；
  我的投稿管理（getUserPostsData、待审核列表、删除分享图/帖子）。
- **他人主页 / 改资料 / 打赏**：他人主页（getUserProfileData + getUserWallpaperPageV2，
  关注、他的壁纸/帖子/粉丝/关注）；换头像（uploadHeadImg）+ 改资料（submitUserData）；
  打赏（详情页静态展示 + 打赏设置页，渠道开关 + 赞赏二维码上传）。
- **联动**：Altcha 人机验证（下载失败含 3004 时弹挑战，本地算 SHA-256 工作量证明，
  通过后重试下载）；下载次数用完按站方文案弹窗，给去任务中心的入口；设置页
  （低功耗/标签页两个本地开关、隐私说明、登录设备说明）；客服与公众号
  （微信公众号「哲风壁纸」在线时间、邮箱 haowallpaper@163.com、商务合作 zfwallpaper、
  QQ 群 867144405）；协议静态页（用户协议/隐私政策/社区规范/软件协议全文来自原站 JS，
  安全保障按站方已核实渠道说明）；设备预览（手机/电脑两种比例）、下载须知
  （原图链接 5 分钟有效、仅能使用一次）、视频原图下载前弹窗。
- **未实测、只认了 JS 的接口**（登录态接口：发帖、评论、任务接取/领取、兑换、打赏设置等）：
  按 GAP_AUDIT.md 第 5 节记的形状实现、lenient 解码、缺字段就隐藏那块 UI；哪个接口实在接不上，
  如实记录、不编数据、不静默跳过。网站上没有的功能（签到/会员/轮播/活动横幅/专题页）没补；
  桌面软件（softwareDetails / 软件协议）不做。
- 关于只写版本号 2.1.0，不写构建日期、构建号、Commit。

## v2.0.0（2026-12-01，原生重做）

5 个 tab（发现/分类/头像/社区/我的）、facet 四组筛选、9 档排序、旧色卡 + K 档、
服务端收藏、详情页原生重做、剩余下载次数、头像裁剪器、本地生成登录二维码、
全部功能性 WebView 删除、我的页重做、社区只读。

## 功能（v1）

- **宽屏 / 竖屏 / 动态**三个列表页：排序分段（最热 / 最新 / 推荐，默认最热）、
  分类 chips 横向滚动（getTypeAll 的 "1" 分类）、上拉翻页、下拉刷新。
  宽屏 2 列 16:9、竖屏 3 列按 rw/rh 比例、动态 2 列带播放角标。
  每张卡显示缩略图、标签、分辨率、下载量。
- **详情页**：静态用 previewPath 大图，动态用 VideoPlayer 播 videoPath
  （加载失败退回缩略图）；标签 chips、分辨率、大小、下载量、收藏量、
  发布时间、分类名；保存到相册（静态存预览图、动态存视频）、分享、
  在原站打开（WKWebView）、本地收藏（UserDefaults）。
- **搜索页**：输入框调 selSearchList 拿联想词，点词调列表（lbName），
  结果 2 列网格；无结果时空态 + 去原站搜按钮。
- **我的页**：本地收藏网格、关于（版本 / commit / 构建号 / 日期）、
  声明、打开哲风壁纸官网（WKWebView，登录后可在站内按站方流程下载原图）。

## 接口来源与密钥轮换风险

- 站点：https://haowallpaper.com ，Nuxt SPA + Spring Boot 后端，
  接口前缀 `https://haowallpaper.com/link`，外层响应
  `{"status":200,"msg":"成功","type":null,"data":...}`。
- 加密：AES-128-CBC + PKCS7，KEY=`68zhehao2O776519`（第 10 位是大写字母 O，
  不是数字 0），IV=`aa176b7519e84710`，按 UTF-8 解析。请求把明文 JSON 加密，
  取原始密文的 Base64（不是 OpenSSL 盐格式），URL 编码后放进 GET 参数 `data`；
  响应 data 同样是 Base64 密文，同一密钥解密，去掉尾部 `\0` 再解析 JSON。
  **不要在请求里加 `__responseCodec` 参数**（不加返回 CBC 格式；加了返回
  `hwa1.` 的 AES-GCM+gzip 新格式，App 不做那套，收到 `hwa1.` 会提示
  「接口格式变了，请用原站浏览」并给原站入口）。
- 请求头（每次请求都带）：`Accept: application/json`、
  `Referer: https://haowallpaper.com/homeView?isSel=false&page=1`、
  `token: ack_<毫秒时间戳><0~999999999 随机数>`（每次请求新生成）。
- 接口：`GET /link/pc/wallpaper/wallpaperList?data=<密文>`（明文 JSON 字段
  page / rows / sortType / wpType / lbId / isFavorites / typeId / lbName）；
  `GET /link/pc/wallpaper/getTypeAll`（无参数，解密后
  `{"1":[分类...],"2":[K 数档...],"3":[颜色...]}`）；
  `GET /link/pc/wallpaper/selSearchList?search=<关键词>`（明文，data 是字符串数组）。
- 图片 CDN：`https://img.haowallpaper.com` + 接口返回的 thumbPath / previewPath，
  不要自己拼日期目录。原图接口 `getCompleteUrl` 匿名返回 401，必须登录，
  所以 App 不调它。

### 密钥轮换风险

KEY / IV 是写死在 `ios/Sources/HaoWallpaper/Crypto.swift` 里的站方密钥，
**站方随时可能轮换**。轮换后全部加密接口会解密失败，列表页会显示中文错误
+ 重试按钮，App 不会白屏或崩溃。届时需要重新抓包拿到新 KEY / IV，
改 `Crypto.swift` 里的两个常量，重新发版。`hwa1.` 格式同理：那是站方的新格式，
App 检测到会直接提示用原站浏览，不会假装能用。

## 构建方法

工程用 XcodeGen 生成（`ios/project.yml` 是唯一事实来源），不要手改
`.xcodeproj`。GitHub Actions 自动构建未签名 IPA：

```bash
cd ios && xcodegen generate
xcodebuild archive \
  -project HaoWallpaper.xcodeproj \
  -scheme HaoWallpaper \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath .build/HaoWallpaper.xcarchive \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=""
```

产物在 Actions 的 `haowallpaper-ipa` artifact（`dist/haowallpaper.ipa`），
用 AltStore / Sideloadly / eSign / 全能签等重签后安装。
构建信息（commit / 构建号 / 日期）由 workflow 在构建前写进
`ios/Sources/HaoWallpaper/BuildInfo.generated.swift`，该文件不进 git；
本地构建时它显示「本地构建」。

## v1.0.1（2026-12-01，修用户反馈的三件事）

- **布局**：卡片图比例模式 `.fill` 会把图撑出列宽、第一行两张卡重叠，
  改成 `.fit`；iOS 26 的 tab 栏是悬浮胶囊，四个页面的滚动区底部都留了
  88pt，最后一行不再被 tab 栏盖住。
- **分类**：getTypeAll 接口本身没变（2026-12-01 重测仍是 CBC 格式）；
  失败时重试 3 次，再失败用 2026-11-30 实测的 9 个分类做静态兜底，
  chips 一直可用，下次启动仍重新拉取最新分类。
- **登录**：站方只支持微信扫码登录（2026-12-01 查站方 JS 确认）：
  原站「登录」弹 WxLogin 二维码（open.weixin.qq.com iframe），扫码确认后
  站方调 `GET /app/appUser/wxLogin?code=&state=`，把用户信息写进 cookie
  `userData`（JSON：{code, userName, userImg, userBrief, token}）。
  App 的 WebView 现在带 UIDelegate（JS 弹框、target=_blank 弹窗）；
  登录成功后 App 从 WebView 的 cookie 读出 token，之后接口都带这个
  token。详情页新增「下载原图」按钮：`GET /common/file/getCompleteUrl/<wtId>`
  拿原图直链保存；返回 202 表示原图正在生成，提示稍后再试。
- **翻页 400 容错**：用户真机翻到第 2 页曾报一次 400，但同样的请求
  （第 1/2/3 页、带分类）这边实测都返回 200，说明不是翻页参数问题，
  是站方偶发失败；现在加载失败先重试 2 次，翻页失败不丢已有内容，
  只在底部给一个重试按钮。

## v1.0.4（2026-12-01，修底部两层 tab 栏，含 v1.0.3 的扫码修法）

用户 2026-12-01 18:45 实拍：v1.0.2 底部有两层栏——上面是自绘的 6 项液态玻璃
胶囊栏，下面还多一层系统栏（宽屏/竖屏/动态/头像/More）。原因：6 个 tab 超过
系统 5 个的上限会收进「更多」，而 `.toolbar(.hidden, for: .tabBar)` 在 iOS 26 上
藏不住系统栏。修法：不用系统 TabView 了，改成 ZStack + 自绘栏自己切 tab，
系统栏彻底没有；切过的 tab 常驻内存（滚动位置、已加载列表都在），没切过的
不挂载、不请求接口。v1.0.3（只含扫码修法）还没发就被这版盖掉，一起发这版。

## v1.0.3（2026-12-01，修扫码登录同一台手机扫不了）

用户 2026-12-01 18:43 实拍：微信扫码提醒页写明登录二维码「仅支持在扫一扫时，
通过摄像头来识别」「暂不支持通过长按图片、扫一扫时从相册读取图片等方式来识别」。
v1.0.2 里写的「截图保存二维码，再到微信扫一扫里选相册图片识别」是错的，
删掉。修法：登录页加「发到其他设备扫码」（ShareLink 发 qrconnect 链接）
和「复制链接」——二维码链接里带了这次登录的 state，在哪台设备上打开、
显示的都是同一个码；用电脑或另一台手机浏览器打开链接显示出二维码，
再用本机微信扫一扫对着屏幕扫，扫完站方把登录结果挂在这个 state 上，
App 的轮询照样收到、自动登录。另：直接用第二台手机扫 App 里显示的码也行。

## v1.0.2（2026-12-01，修用户反馈的五件事）

- **扫码登录（App 内直接出二维码）**：之前点登录是打开原站网页、
  再找原站右上角的登录按钮，用户说没有扫码入口。现在 `WeChatLoginView`
  直接拼站方 WxLogin 的 qrconnect 链接（appid `wx5b6879182de50dd6`、
  scope `snsapi_login`、redirect_uri 是站方的 wx_login_callback、
  state 是 App 生成的 uuid）出二维码，扫码确认后 App 每 2 秒轮询
  `GET /link/app/appUser/stateLogin`（加密参数 `{"state": uuid}`，
  站方 `BgXiOkwf.js` 的 `Rt()` 就是这么问的），拿到用户信息
  `{code, userName, userImg, userBrief, token}` 就算登录成功。
  二维码约 2 分钟过期，过期可点按刷新。我的页登录按钮、详情页
  「下载原图」未登录时都弹这个二维码页，不再跳去原站网页。
- **下载原图直接下**：登录后点「下载原图」调 getCompleteUrl 拿站方
  给的原图直链（`dw1.haowallpaper.com` 的一次性签名链接，5 分钟过期、
  仅能用一次），拿到立刻直接下载保存到相册，不用复制链接、
  不用跳浏览器、不用 Edge。详情页登录成功后自动接着下载，不用再点一次。
  另外 getCompleteUrl 现在也带站方 `x-hw-trace` 签名头
  （`DownloadTrace.swift`，照站方 `l6-GYTQ3.js` 的 `ro()`/`oo()` 抄的：
  HMAC-SHA256，密钥是站方 JS 里的 `Qa`）。
- **自己选页**：列表底部加翻页栏（上一页 / 第 X 页 / 共 Y 页 / 下一页），
  点页码可以输入任意页跳转，也有常用页码快捷按钮，跟原站分页一样。
- **加载失败 / 分类没反应 / 搜索 400**：三个症状一个根——站方会限流，
  App 之前失败就 1 秒 1 次连着重试，越重试越限流；而且加载进行中时
  点分类/点搜索会被 `guard !isLoading` 悄悄丢掉，看着像没反应。
  现在照站方自己的客户端做：所有 `/link` 接口请求串行化、间隔 ≥1.3 秒
  （`APIThrottle`，站方 `Do` 包装器 + `po=1300`）；400/429 在接口层
  退避重试（2 秒、4 秒），调用方不再连着重试；点分类/点搜索取消上一次
  没跑完的加载、立刻开始新的，点了就有反应；翻页失败底部按钮显示
  真实原因（如“请求过于频繁（429）”）。
- **搜索**：之前搜索传 `wpType: "1,2,3,4,5,6"`，实测站方这时忽略搜索词、
  直接返回全部（total 24000）；只有传单个 wpType 时搜索才真的过滤
  （`wpType "1"` 搜“美女” total 9842）。现在搜索页加宽屏/竖屏切换，
  按单个 wpType 搜，跟原站按页搜一致。
- **头像 tab**：原站顶栏有「头像制作」（headImgView），App 里一直没有。
  现在底部加第六个 tab「头像」：跟原站一样调列表接口、wpType "1"、
  默认 sortType 4（2026-12-01 实测返回 200），方形 3 列网格。
  系统 tab 栏超过 5 个会把多的收进「更多」，所以系统栏藏掉、改用
  自绘液态玻璃胶囊栏，6 个 tab 一样宽。头像裁剪工具（原站的 ImgCutter）
  这版还没做，点了头像进详情页、保存/下载原图跟其他 tab 一样。

## 已知限制

- **原图需登录**：匿名只能保存 2K 预览图（详情页按钮下标注了）；登录后
  详情页「下载原图」按钮调 getCompleteUrl 拿原图直链保存（202 表示原图
  正在生成，稍后再试）。登录状态由用户真机验证（扫码后 App 是否读到 token）。
- **搜索 lbName 可能 0 结果**：实测 `wallpaperList` 传 `search:"猫"` 返回 0 条、
  `lbName:"猫"` 也返回 0 条。搜索页不假装精确：点联想词后有结果就展示，
  没有就显示空态 + 去原站搜按钮。
- **密钥可能轮换**：见上节。
- **组合 wpType 已实测可用**（2026-11-30）：动态 tab 的 `"3,4,5,6"` total 12371，
  搜索的 `"1,2,3,4,5,6"` total 24000，`"5,6"` total 1297。
- **rows 只能用 12**（2026-11-30 实测）：`rows=24` 返回 400「壁纸分页参数不正确」，
  代码默认 12，异常时自动退回 12 再试一次。

## 声明

非官方第三方客户端，壁纸版权归原作者与哲风壁纸所有，仅供个人欣赏。
App 内图片均来自 haowallpaper.com 在线加载，不打包进 App；
原图下载需原站账号登录。
