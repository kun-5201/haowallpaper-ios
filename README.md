# 哲风壁纸 HaoWallpaper

haowallpaper.com 的非官方第三方 iOS 客户端（SwiftUI，iOS 16.2+）。
只做浏览、搜索、收藏和预览图保存；登录后可在 App 内下载原图 4K。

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
