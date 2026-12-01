# 哲风壁纸 v2.0 原生重做方案

> 调查日期：2026-12-01。依据：`~/workspace/haowallpaper-ios/README.md`、
> 站方 JS（`/tmp/hao_js2`，2026-12-01 下载的 `_nuxt/*.js`）、
> 现有 App 全部源码、以及 `getFacetAll` / `wallpaperList` 等接口的
> 2026-12-01 实测（facet 参数 `category` / `color` / `layout` / `mood`
> 均已实测确实过滤）。敏感值（AES 密钥、HMAC 密钥）不在本文出现，
> 仍以 `Crypto.swift` / `DownloadTrace.swift` 里的为准。
>
> 用户定方向（2026-12-01 18:47–18:49）：不要套网站壳子，做真正的原生 App；
> 界面自己设计；该有的功能都在 App 里原生实现；分类分好、那个是那个；
> 资源接口和登录接口继续用原网站的。长期规则：以后做的软件都不要出现构建日期。

---

## 一、原站功能全清单

站方是 Nuxt SPA + Spring Boot，接口前缀 `https://haowallpaper.com/link`，
外层 `{"status":200,"msg":"成功","type":null,"data":...}`，加密接口用
AES-128-CBC（请求 `?data=<密文 Base64>`，响应 `data` 同样解密）。
匿名请求头 `token: ack_<毫秒><随机数>`；登录后用 userData 里的 token。
所有 `/link` 请求站方自己串行化、间隔 ≥1300ms，429 睡 1500ms 再试一次。

下表「App 状态」指 v1.0.4。

### 1. 浏览壁纸

| 功能 | 说明 | 接口 / 关键参数 | App 状态 |
|---|---|---|---|
| 宽屏列表 | 电脑静态壁纸 | `GET /pc/wallpaper/wallpaperList`，明文 `{page, rows:12, sortType, wpType:"1", lbId:"", isFavorites:false}` | 已实现 |
| 竖屏列表 | 手机静态壁纸 | 同上，`wpType:"2"`，站方默认 `rows:13` | 已实现 |
| 动态列表 | 电脑+手机动态壁纸 | 同上，`wpType:"3,4,5,6"` | 已实现 |
| 头像列表 | 原站 headImgView，方形图源 | 同上，`wpType:"1"`，默认 `sortType:4`，`rows:12` | 已实现（只有列表，无裁剪工具） |
| 排序 9 档 | 站方排序不是 3 档，是 9 档：1 最新、2 推荐的、3 昨日热门、4 近三天热门、5 上周热门、6 上月热门、7 近3月热门、8 近半年热门、9 去年热榜；宽屏/竖屏默认 3，头像默认 4 | `sortType: 1–9` | 未实现（App 只有最热/最新/推荐 3 档） |
| 分页 | `pages`/`total`；`capped:true` 时总页数封顶 2000 页 | 返回 `{capped, list, pages, total}`；`rows` 只能 12（24 返回 400「壁纸分页参数不正确」） | 已实现（翻页栏+跳页） |
| 旧分类筛选 | `getTypeAll` 的 `"1"`：9 个旧分类（魅力｜迷人、自制｜艺术、安逸｜自由、科幻｜星云、动漫｜二次元、自然｜风景、游戏｜玩具、程序｜代码、未定义） | `GET /pc/wallpaper/getTypeAll`（无参数），筛选传 `typeId` | 已实现（chips 横排） |
| 旧色系筛选 | `getTypeAll` 的 `"3"`：8 个旧色系（偏蓝/偏绿/偏红/灰白/紫粉/暗色/偏黄/其他颜色，带色值） | 筛选传 `colorId` | 未实现（App 只取了 `"1"`，`"3"` 没用） |
| K 数档 | `getTypeAll` 的 `"2"`：1K–24K 共 24 档（分辨率档位） | 字典接口已返回，列表参数未确认是否接 `typeId` 之外的字段 | 未实现 |
| **新 facet 筛选** | 站方现行筛选体系，`getFacetAll` 返回：`category` 17 类、`color` 14 色、`layout` 15 种版式、`mood` 9 种心情、`lumaDark:30` / `lumaLight:65`（明暗阈值） | `GET /pc/wallpaper/getFacetAll`（无参数）；筛选直接进列表明文：`category=cat_anime`、`color=clr_blue`、`layout=lay_left`、`mood=mood_heal`（2026-12-01 全部实测过滤生效，total 从 24000 变到 21202 / 14690 / 23716 / 18190） | 未实现（这是 v2.0 分类重做的核心） |
| facet·分类 17 类 | 动漫次元、自然风景、游戏、艺术插画、美女、帅哥、明星影视、Cosplay、古风国风、动物萌宠、花卉植物、城市建筑、科幻宇宙、简约创意、汽车、军事题材、其他（每类带英文名和 hint，如「二次元 · 卡通 · 国漫 · Q版」） | id 形如 `cat_anime`，`scope:"all"` | 未实现 |
| facet·颜色 14 色 | 红/橙/黄/绿/青/蓝/紫/粉/棕/白/灰/黑/黑白/多彩（带 swatch 色值） | id 形如 `clr_blue` | 未实现 |
| facet·版式 15 种 | 分三组：「放图标的地方」（左侧留白/右侧留白/上方留白/下方留白）、「主体位置与大小」（主体居中/大特写/小主体大场景/人物全身）、「画面形式」（简洁干净/满屏铺满/背景虚化/平铺图案/对称构图/纵深透视/俯瞰航拍）；每种带 `scope: pc / mobile / all` | id 形如 `lay_left` | 未实现 |
| facet·心情 9 种 | 治愈温馨、清新明亮、唯美浪漫、宁静淡雅、酷炫帅气、暗黑神秘、忧郁伤感、可爱俏皮、大气震撼 | id 形如 `mood_heal` | 未实现 |
| 比例筛选 | 旧参数 `ratioId` / `ratioVal` 仍在路由 query 里；实测 `ratioId:1` 只返回 1 条，说明 ratioId 不是常用筛选值，用法待定 | 列表明文 `ratioId` / `ratioVal` | 未实现（先不接，等摸清） |
| 浏览日志 | 看图行为上报（站方统计用） | `GET /pc/look/userClick`、`GET /pc/look/savaLookWebsiteLog` | 未实现（App 可不做，不影响功能） |

### 2. 搜索

| 功能 | 说明 | 接口 / 关键参数 | App 状态 |
|---|---|---|---|
| 关键词联想 | 输入即出联想词 | `GET /pc/wallpaper/selSearchList?search=<词>`（明文，返回字符串数组）；竖屏页对应 `/pc/wallpaperMobile/selSearchList` | 已实现 |
| 标签搜索 | 点联想词按标签搜；组合 wpType 会忽略搜索词，必须传单个 wpType | `wallpaperList` 传 `lbName`（或 `search`），`wpType:"1"` 或 `"2"` | 已实现（宽屏/竖屏切换） |
| 以图搜图 | 传一张图找相似壁纸；浏览页 `imgSearch` 参数、裁剪框 | `POST /pc/wallpaper/pictureSearch`（站方配置里的 `picture_search`）；上传参数在懒加载 chunk 里，未摸清 | 未实现 |
| 搜索 0 结果 | 部分词（如「猫」）站方返回 0 条，不是 App 的 bug | — | 已实现（空态+去原站搜按钮——v2.0 应去掉 WebView，改原生提示） |

### 3. 详情页（原站 homeViewLook / mobileViewLook）

| 功能 | 说明 | 接口 / 关键参数 | App 状态 |
|---|---|---|---|
| 大图/视频预览 | 静态 `previewPath`（约 2K），动态 `videoPath`；裁剪用的图另有 `/common/file/getCroppingImg/<fileId>`（视频取帧）和 `/common/file/getVideoReduce/` | CDN `img.haowallpaper.com` + path 直链 | 已实现（VideoPlayer 循环播，失败退回缩略图） |
| 信息展示 | 标签、分辨率 rw×rh、大小 fileMb、下载量、收藏量、发布时间、分类名 | 列表项字段自带 | 已实现 |
| 服务端收藏 | 点爱心调服务端收藏，收藏量实时变；未登录不允许 | `POST /pc/viewer/mutation/wallpaper-favorite`（加密，authMode required，`{wallpaperIds:[id]}` 批量）；批量查状态 `POST /pc/viewer/state`（`{wallpaperIds:[...]}`）；列表 `isFavorites:true`（匿名调返回 305，必须登录） | 未实现（App 只有本地 UserDefaults 爱心，不跟账号同步，换手机就丢） |
| 评论区 | 壁纸评论列表（分页 cursor）、楼中楼回复、折叠评论、发评论、回复、点赞、置顶（作者）、删除、举报 | `GET /pc/wallpaper/comment/list {wtId, sort, size:10, cursor}`；`GET.../replies {rootId, size:20, cursor}`；`GET.../folded`；`GET.../foldHead {commentId}`；`POST /pc/comment/create {source:2, objectId:wtId, content, clientRequestId, replyToId?}`（登录）；`POST /pc/comment/pin {source:2, commentId, pinned}`；`POST /pc/comment/delete`；`POST /pc/comment/report`；`POST /pc/viewer/mutation/wallpaper-comment-like` | 未实现 |
| 作者 + 关注 | 详情页作者区，关注作者 | `POST /pc/viewer/mutation/user-follow`（`{userIds:[...]}`）；作者主页见 §6 | 未实现 |
| 相关合集 | 详情页「相关合集」 | 看详情页懒加载 chunk（`RelatedCollections` 组件），端点未摸清 | 未实现（端点待抓） |
| 打赏 | 详情页有打赏组件（`appreciate`） | 端点未摸清（chunk 未下载） | 未实现（建议不做，见 §5） |
| 所属板块 | 壁纸属于哪些社区板块 | `GET /pc/forumBoard/ofWallpaper {wtId}` | 未实现 |

### 4. 登录 / 账号

| 功能 | 说明 | 接口 / 关键参数 | App 状态 |
|---|---|---|---|
| 微信扫码登录 | 唯一登录方式。App 拼 qrconnect 链接出码，`state` 是 App 生成的 uuid；扫码确认后轮询拿用户信息 | qrconnect（`appid wx5b6879182de50dd6`、`scope snsapi_login`、`redirect_uri https://haowallpaper.com/link/app/appUser/wxLogin`、`state=<uuid>`、`self_redirect=true`）；`GET /app/appUser/stateLogin`（加密 `{"state": uuid}`，每 2 秒，最多约 115 秒；305=失效；429=限流）；返回 `{code, userName, userImg, userBrief, token}`，cookie `userData`（150 天） | 已实现（v1.0.4 加「发到其他设备扫码」+复制链接；微信不让相册识别登录码） |
| 退出登录 | 清 token + 清 userData cookie | `GET /app/appUser/exitLogin`（站方有此接口；App 目前只清本地+WebView cookie） | 基本实现（v2.0 改调接口退出） |
| 票据登录 | 站方后台「登录该用户」功能，ticket 2 分钟失效 | `POST /app/appUser/systemTicketLogin {ticket}` | 原站后台入口，不做 |
| 登录状态同步 | 登录后所有接口 `token` 头换成用户 token；`x-hw-trace` 里的 userId 用 `code` | AuthStore 已做 | 已实现 |

### 5. 下载原图

| 功能 | 说明 | 接口 / 关键参数 | App 状态 |
|---|---|---|---|
| 原图直链 | 登录后拿一次性签名直链（dw1 域名，5 分钟过期、仅能用一次），拿到立刻下载 | `GET /common/file/getCompleteUrl/<wtId>`（`token` 头 + `x-hw-trace` 签名头；匿名 401；202=原图正在生成，站方再拿 ticket 轮询） | 已实现 |
| 每日 10 次 | 每天可下载原图 10 次；下完提示「今日剩余下载次数」；剩 0 次弹任务中心 | `GET /common/file/getDownImgCount {soType, wtId}`（soType：动态=3，静态=1；匿名返回 -999）；返回剩余次数 | 未实现（App 没调，不知道剩几次） |
| 预览图保存 | 匿名也能存 2K 预览图/视频 | CDN 直链下载到相册 | 已实现 |

### 6. 头像制作（原站 headImgView + ImgCutter）

| 功能 | 说明 | 接口 / 关键参数 | App 状态 |
|---|---|---|---|
| 头像图源列表 | 见 §1 头像列表（wpType "1"，sortType 4） | 同 §1 | 已实现（列表） |
| 原生裁剪器 | 站方 ImgCutter：裁剪框 280×280（手机 200），滚轮缩放、拖动、锁定滚动；裁出 PNG（`quality:99999`）；右下角水印「哲风壁纸」绿色 12px；大/中/小三档圆形预览；视频壁纸先取帧 | 取图用 `/common/file/getCroppingImg/<fileId>`（把 preview/video-reduce 地址换成可裁剪图）；裁剪本身是客户端做的，无服务端裁剪接口 | 未实现（v2.0 重点，见 §4） |
| 下载头像 | 点下载先记一次，再下裁好的 PNG（文件名 `头像.png`） | `POST /pc/wallpaper/savaHandImgDown {wtId}` | 未实现 |
| 换自己的头像 | 上传图片当账号头像（跟上面「用壁纸做头像」是两回事） | `POST /common/file/uploadHeadImg`（文件上传）；`GET /common/file/profileImageQuota`（查上传额度） | 未实现（上传参数未摸清） |

### 7. 壁纸社区（原站 wallpaperForum）

| 功能 | 说明 | 接口 / 关键参数 | App 状态 |
|---|---|---|---|
| 社区首页汇总 | 帖子流 + 分享用户 + 作者板块 + 帖子板块 | `GET /pc/posts/getWallpaperForumData`（匿名可读；返回 `{posts, shareUsers, authorBoards, postBoards}`）；本人数据 `GET /app/appUser/getUserPostsData`（登录） | 未实现 |
| 板块 | 板块列表、板块详情、板块目录、今日板块 | `GET /pc/forumBoard/list`（匿名，带缓存/兜底）；`GET /pc/forumBoard/detail {slug}`；`GET /pc/forumBoard/directory`；`GET /pc/forumBoard/today`；`GET /pc/forumBoard/communityToday` | 未实现 |
| 帖子详情 | 看帖 | `GET /pc/posts/view`（参数未细看，chunk 未下载完） | 未实现 |
| 帖子评论 | 评论列表、楼中楼、折叠评论、发评论、回复 | `GET /pc/posts/comment/getPostsCommentList`；`GET.../getReplyCommentList`；`GET.../getFoldedCommentList`；`POST /pc/posts/comment/userComment`；`POST /pc/posts/comment/answerComment` | 未实现 |
| 帖子互动 | 点赞、收藏、想要（post-same-want）、关注帖子（post-watch）、评论点赞 | `POST /pc/viewer/mutation/post-like` / `post-favorite` / `comment-like`（`{postIds / commentIds}`） | 未实现 |
| 发帖 | 发布帖子（标题+内容+图） | 提交端点在懒加载 chunk 里，未摸清；发帖要过审核（有「我的待审核帖子」） | 未实现 |
| 我的帖子/待审核/删除 | 个人中心投稿管理 | `GET /pc/posts/getUserPostsList`（加密 `{searchFrom}`，soType 1/2）；`GET /pc/posts/getMyPendingPostsList`；`GET /pc/posts/deleteMyPosts` | 未实现 |
| 我的壁纸/待审核/删除 | 个人中心壁纸投稿管理 | `GET /pc/wallpaper/getMyPendingWallpaperList`；`GET /pc/wallpaper/deleteMyWallpaper` | 未实现 |

### 8. 上传发布壁纸（原站 issuePosts）

| 功能 | 说明 | 接口 / 关键参数 | App 状态 |
|---|---|---|---|
| 上传文件 | 选图/视频上传（支持批量），上传基地址是文件接口 | `POST /common/file/uploadWallpaper`（multipart，站方配置 `upload_wallpaper`）；另有 `uploadImg`、`uploadHeadImg`、`reward/uploadImg` | 未实现 |
| 发布壁纸 | 填标题/标签/分类/版权声明后提交，入审核 | 提交记录的端点在懒加载 chunk（issuePosts 页）里，未摸清 | 未实现 |
| 版权声明 | 上传时声明内容来源（原创/转载等） | `POST /pc/contentOrigin/batchDeclare`；查询 `.../batchCandidates`、`.../batchSummary` | 未实现 |

### 9. 用户主页（原站 userProfile）

| 功能 | 说明 | 接口 / 关键参数 | App 状态 |
|---|---|---|---|
| 他人主页 | 头像、简介、他的帖子、他的壁纸 | 路由 `/userProfile/<id>`；`GET /pc/posts/getUserPostsList`（加密 searchFrom，soType 区分帖子/壁纸） | 未实现 |
| 关注/取关 | 关注用户 | `POST /pc/viewer/mutation/user-follow` | 未实现 |

### 10. 消息通知

| 功能 | 说明 | 接口 / 关键参数 | App 状态 |
|---|---|---|---|
| 系统通知 | 通知铃铛：未读数、通知列表（分 type）、标已读 | `GET /pc/notify/getNtfyCount {v}`；`GET /pc/notify/getNtfyAllCount`；`GET /pc/notify/getPostsList {page, type, v}`（type=4 时匿名也可）；`GET /pc/notify/lookNtfy {type, v}` | 未实现 |
| 个人通知 | 我的通知收件箱：轮询新通知、列表、标已读到某条 | `GET /pc/userNotice/pulse {after, v?}`；`GET /pc/userNotice/list {page}`（返回 `{list, hasMore}`）；`POST /pc/userNotice/markRead {upToId}` | 未实现 |

### 11. 任务中心 / 奖励

| 功能 | 说明 | 接口 / 关键参数 | App 状态 |
|---|---|---|---|
| 任务中心 | 任务列表、接取任务、领取奖励、待领取、领取历史（下载次数用完会弹任务中心） | `GET /pc/userTask/getTaskCenter`；`POST /pc/userTask/acceptTask {taskId}`；`GET /pc/userTask/claim`；`GET /pc/userTask/getPendingClaims`；`GET /pc/userTask/getRewardHistory`（均登录） | 未实现 |
| 奖励 | 我的奖励、保存奖励、删除奖励（奖励配图上传） | `GET /pc/reward/my`；`POST /pc/reward/save`；`POST /pc/reward/delete`；`POST /pc/reward/uploadImg` | 未实现 |

### 12. 人机验证 / 安全

| 功能 | 说明 | 接口 / 关键参数 | App 状态 |
|---|---|---|---|
| Altcha 验证 | 下载/发帖等敏感操作前的人机验证（PoW，JS 小部件） | `GET /pc/certify/challenge`；`POST /pc/certify/verify` | 未实现（App 目前没触发过；iOS 需自己算 SHA-256 PoW 或内嵌 JS，见 §5） |
| x-hw-trace | 下载原图等接口的 HMAC 签名头 | `DownloadTrace.swift` 已实现 | 已实现 |

### 13. 设置 / 其他（原站）

| 功能 | 说明 | App 状态 |
|---|---|---|
| 暗黑模式 | 站方有 darkMode 开关；App 跟随系统即可（SwiftUI 原生支持） | 未实现（跟随系统=零成本） |
| 关闭动效、下载编辑、跳转新页等 | 站方一堆网页偏好（`closeAnime`、`downEdit`、`isJumpBlank`、`isLookFrame`、`isShowTab`、`isPwa` 等），都是网页端的 | 不做（网页端才有意义） |
| QQ 群 | 站方「问题反馈」页列 QQ 群（群名、状态、群号、群二维码） | 未实现（`GET /pc/public/getQQList`，直接调） |
| 桌面软件页 | 原站 `softwareDetails`，桌面客户端下载页 | 原站只是个入口，App 里不做（iOS 用不上） |
| 隐私/协议页 | `privacyView` / `softwareAgreement` / `softwarePrivacy` / `communityGuidelines` / `safeguard` | 原站只是个入口，App 里放静态文案或链接即可 |
| 壁纸社区入口、头像制作入口 | 顶栏入口 | v2.0 做成原生 tab，见 §4 |

---

## 二、现有 App 覆盖清单（v1.0.4）

### 已有的页面和功能

| 页面 | 功能 | 备注 |
|---|---|---|
| 发现（6 个 tab 之一，实际是 4 个列表页共用 `WallpaperListView`） | 宽屏/竖屏/动态/头像 4 个列表；排序 3 档；旧分类 chips；上拉翻页+下拉刷新；底部翻页栏+跳页；失败重试 | 4 个 tab 共用一套代码，只换 `ListKind` |
| 详情页 `DetailView` | 大图/视频预览、标签、信息、保存预览图、下载原图、本地收藏、分享 | 见下「套壳点」 |
| 搜索页 `SearchView` | 联想词、标签搜（宽屏/竖屏切换）、结果网格、上拉翻页 | 见下「套壳点」 |
| 我的页 `ProfileView` | 微信扫码登录/退出、本地收藏网格、关于（版本/Commit/构建号）、声明、打开官网 | 「构建日期」行已按用户要求删掉（v1.0.4 build 6）；「构建号」行也建议 v2.0 删掉 |
| 登录页 `WeChatLoginView` | App 内出微信二维码、2 秒轮询 stateLogin、过期刷新、发到其他设备扫码、复制链接 | 二维码本身是站方 qrconnect 页（WKWebView 套的壳，见下） |
| 基础设施 | `APIClient`（加密+限流 1.3s+退避）、`Crypto`、`DownloadTrace`、`AuthStore`（token 存 UserDefaults）、`FavoritesStore`（本地收藏）、`PhotoSaver`、`AppState`（旧分类+静态兜底） | 接口层是 v2.0 能直接复用的部分 |

### 照抄网站 / 套 WebView 的地方（v2.0 要改掉的）

1. **6 个 tab 就是网站顶栏的翻版**：宽屏/竖屏/动态/头像/搜索/我的 = 网站 `homeView / mobileView / headImgView` + 搜索 + 我的；连排序、分类 chips、翻页栏的排布都照网站来，没有 App 自己的信息架构。
2. **分类只抄了一半**：只用了 `getTypeAll` 的 `"1"`（9 个旧分类），`"3"` 旧色系、`"2"` K 数档没接；站方现行的 facet 体系（17 类+14 色+15 版式+9 心情）完全没用——这就是用户说的「分类没分好」。
3. **排序只抄了 3 档**：站方有 9 档（昨日热门/近三天热门/上周热门/上月热门/近3月热门/近半年热门/去年热榜），App 只有最热/最新/推荐。
4. **详情页「在原站打开」**：`DetailView` 有 WebViewSheet 打开 `homeViewLook/<wtId>`，等于详情页有一半功能在网页里（评论、收藏、作者都在网页那头）。
5. **搜索空态「去原站搜」**：`SearchView` 无结果/格式变化时给 WebView 去原站搜。
6. **我的页「打开哲风壁纸官网」**：`ProfileView` 整个官网 WebView 入口，登录后「在站内按站方流程下载原图」——这是 v1.0.1 留下的壳，v1.0.2 之后登录和下载原图已原生，但入口还在。
7. **登录二维码是 WKWebView 套站方 qrconnect 页**：`WeChatLoginView` 的 `QRWebView` 直接加载微信 qrconnect 页面；cookie 兜底（`applyUserDataCookie`）还依赖 WebView 的 cookie。v2.0 应改成：App 自己画二维码（qrconnect 链接拼好后本地生成二维码图，不加载微信页面），轮询不变，WebView 只作为彻底兜底。
8. **格式变化兜底全是「去原站浏览」**：`formatChangedView`（列表、搜索）遇到 `hwa1.` 就让用户去官网，等于是把接口升级的锅甩给用户。
9. **本地收藏 ≠ 站方收藏**：`FavoritesStore` 只存 UserDefaults，登录后也不跟账号同步；站方收藏（`wallpaper-favorite`）完全没接。
10. **「我的」页没有账号体系的样子**：只有登录行+本地收藏+关于，没有下载次数、我的投稿、我的帖子、消息、任务——站方账号有的东西 App 里都没有。
11. **头像 tab 只有列表**：原站 headImgView 的核心是 ImgCutter 裁剪工具，App 只有图源列表，点了进详情页，跟普通壁纸没区别——「那个是那个」没分清。

---

## 三、v2.0 重做方案

### 设计原则

1. **零 WebView 做功能**：浏览、搜索、详情、登录、收藏、评论、头像制作、社区、通知全部原生；WebView 只留一个「在浏览器里打开原站」的外链（可有可无），且不在任何主流程里出现。
2. **分类分清楚、那个是那个**：宽屏/竖屏/动态/头像四者是四种内容，各自独立；本地收藏和站方收藏分两栏；「用壁纸做头像」和「换自己的头像」是两个功能；壁纸和社区帖子是两种内容。
3. **用站方的新 facet 体系做分类**：17 类 + 14 色 + 15 版式 + 9 心情，四组筛选可叠加；旧 9 分类只作兼容（站方还在返回，但新筛选已覆盖它，v2.0 不再主推）。
4. **登录和资源接口继续用原站的**：不自建后端；密钥、限流（1.3s）、`hwa1.` 检测、`x-hw-trace` 全部沿用 v1 的实现。
5. **我的页不再出现构建日期、构建号、Commit**（用户长期规则）；版本只写 `2.0.0` 这种版本号。

### 建议的新界面结构（5 个 tab）

6 个 tab 挤、且「搜索」不值得占一个 tab。改成 5 个：

| Tab | 放什么 | 备注 |
|---|---|---|
| **发现** | 顶部搜索框（常驻，点进搜索页）+ 今日热门流（默认 sortType 3 昨日热门）+ 快捷筛选 chips（热门分类前 6 + 颜色点）+ 排序切换（9 档，横滑） | 首页就是「先看图」：文字（标题/标签）先出，图后出；2 列瀑布流（宽屏 16:9、竖屏按比例） |
| **分类** | 独立分类页，四组筛选分开展示：① 内容分类 17 类（带 hint 的宫格/列表）② 颜色 14 色（色块点）③ 心情 9 种（chips）④ 版式 15 种（按三组分：放图标的地方/主体位置与大小/画面形式，竖屏只显示 scope 含 mobile 的）；选完进筛选结果页（复用列表，参数带 `category`/`color`/`mood`/`layout`） | 这是「分类好」的主战场；旧 9 分类不再展示，只在筛选结果页的「旧分类」里兼容 |
| **头像** | 头像图源列表（方形 3 列，sortType 4 默认）+ 点图进**原生裁剪器**（见下）；顶部一句话说明「选图 → 裁剪 → 保存头像」 | 头像 tab 从「又一个列表」变成「一个工具」 |
| **社区** | 论坛首页：帖子流（`getWallpaperForumData` 的 `posts`）+ 板块横排（`authorBoards` / `postBoards`）+ 点板块进板块页（帖子列表）+ 点帖子进帖子详情（内容+评论列表） | v2.0 只做「看」，发帖/回帖放 v2.1 |
| **我的** | 登录区（头像+昵称+简介，未登录显示扫码登录）+ 数据行：今日剩余下载次数（`getDownImgCount`）、站方收藏（`isFavorites:true` 列表）、本地收藏、我的帖子、我的壁纸投稿、待审核、消息通知（未读数）、任务中心、设置（暗黑跟随系统/清理缓存/关于/QQ群）+ 退出登录 | 账号该有的东西都在这一页 |

- **搜索页**（从发现顶部进入，不占 tab）：联想词 + 标签搜 + 以图搜图入口（v2.1，先留入口位）；结果页带筛选（宽屏/竖屏/分类）。
- **详情页**（原生重做）：全屏大图/视频（点按可收起信息栏）+ 信息区（标签可点进搜索、分辨率、大小、下载量、收藏量、发布时间、分类）+ 操作栏（保存预览图 / 下载原图（带剩余次数） / 服务端收藏（登录后实时） / 分享）+ 作者区（头像+名字+关注按钮）+ 评论区（列表+发评论框，登录后）+ 相关合集（端点摸清后接）。
- **头像裁剪器**（原生，替代 ImgCutter）：选图后进裁剪页——图片可拖动/双指缩放（裁剪器内缩放不违反「不缩放」规则，那是 Lizi 的规则，与本站无关；此处缩放是裁剪操作本身）→ 正方形裁剪框（可调大小，默认 280）→ 大/中/小三档圆形实时预览 → 右下角水印「哲风壁纸」（站方 ImgCutter 自带，保留）→ 导出 PNG 到相册 → 同时 `POST savaHandImgDown {wtId}` 记一次。视频壁纸先调 `getCroppingImg` 取帧再裁。

### 优先级三档

#### 必须有（v2.0 一起发）

| # | 功能 | 难度判断 |
|---|---|---|
| 1 | 新 tab 结构（发现/分类/头像/社区/我的）+ 发现页 + 分类页 | App 端重构为主；接口全是现成的 |
| 2 | facet 四组筛选（17 类/14 色/9 心情/15 版式）+ 筛选结果页 | 直接调现成接口（`getFacetAll` + 列表 `category`/`color`/`mood`/`layout`，已实测过滤生效） |
| 3 | 排序 9 档 | 直接调现成接口（`sortType 1–9`） |
| 4 | 旧色系筛选（`colorId`）+ K 数档展示 | 直接调现成接口（`getTypeAll` 的 `"3"`/`"2"` 已返回；K 数档的列表参数待确认，先只展示、不接筛选） |
| 5 | 服务端收藏（点爱心同步账号 + 我的页站方收藏列表） | 直接调现成接口（`wallpaper-favorite` mutation + `viewer/state` + `isFavorites:true`；匿名 305，需登录态） |
| 6 | 详情页原生重做（作者区+关注、评论区列表、操作栏带剩余次数） | 直接调现成接口（评论列表/关注 mutation 都是现成的；评论区「发评论」放 v2.1 也可，但列表必须有） |
| 7 | 下载剩余次数显示（我的页 + 下载原图按钮旁） | 直接调现成接口（`getDownImgCount`，匿名 -999） |
| 8 | 头像原生裁剪器（裁剪+三档预览+水印+保存+记一次） | App 端工作为主（CoreGraphics 裁剪本地做）；只调现成接口（`getCroppingImg` 取图 + `savaHandImgDown` 记一次） |
| 9 | 登录二维码本地生成（不用 WKWebView 加载 qrconnect 页）+ 轮询不变 | App 端工作为主（CoreImage `CIQRCodeGenerator` 生成二维码；轮询 `stateLogin` 不变）；WebView 只留彻底兜底 |
| 10 | 删掉全部功能型 WebView（详情「在原站打开」、搜索「去原站搜」、我的「打开官网」、格式变化兜底） | 删除代码；`hwa1.` 时改为原生报错+重试，不甩给用户 |
| 11 | 我的页重做（数据行：剩余次数、站方收藏、本地收藏、消息未读数、任务入口、QQ群、关于只留版本号） | 直接调现成接口（`getNtfyCount` 未读数、`getQQList`） |
| 12 | 社区「看」：论坛首页 + 板块页 + 帖子详情 + 帖子评论列表 | 直接调现成接口（`getWallpaperForumData`、`forumBoard/list|detail`、`posts/view`、`posts/comment/getPostsCommentList`，大多匿名可读） |

#### 应该有（v2.1）

| # | 功能 | 难度判断 |
|---|---|---|
| 13 | 发评论/回复评论/评论点赞（壁纸+帖子） | 直接调现成接口（`comment/create`、`posts/comment/userComment|answerComment`、`* -like` mutation；发评论可能触发 Altcha，见 18） |
| 14 | 发帖（标题+内容+图） | 要拼新接口（提交端点在未下载的懒加载 chunk 里，需再抓 issue-posts 页 JS；另有审核流程） |
| 15 | 以图搜图 | 要拼新接口（`pictureSearch` 上传参数未摸清，需抓浏览页懒加载 chunk） |
| 16 | 消息通知页（系统通知列表+个人通知列表+标已读） | 直接调现成接口（`notify/getPostsList`、`userNotice/list|markRead|pulse`） |
| 17 | 任务中心页（任务列表+接取+领取） | 直接调现成接口（`userTask/getTaskCenter|acceptTask|claim|getPendingClaims|getRewardHistory`；任务内容是站方运营配置，App 只做展示） |
| 18 | 人机验证 Altcha（下载/发帖触发时） | 要拼新接口 + 客户端 PoW（`certify/challenge|verify` 流程需再抓；iOS 需自己算 SHA-256 PoW 或内嵌轻量 JS；目前 App 没触发过，可先做「触发时提示去原站操作」的降级，再原生化） |
| 19 | 我的投稿管理（我的帖子/壁纸、待审核列表、删除） | 直接调现成接口（`getUserPostsList`、`getMyPendingPostsList|WallpaperList`、`deleteMyPosts|Wallpaper`） |
| 20 | 他人主页（头像/简介/他的帖子+壁纸）+ 关注 | 直接调现成接口（`getUserPostsList` + `user-follow`） |
| 21 | 换自己的头像（上传图片当账号头像+查额度） | 要拼新接口（`uploadHeadImg` / `profileImageQuota` 上传参数未摸清） |
| 22 | 相关合集（详情页） | 要拼新接口（`RelatedCollections` 端点在未下载的 look chunk 里，需再抓） |
| 23 | 所属板块（详情页显示壁纸属于哪些板块） | 直接调现成接口（`forumBoard/ofWallpaper {wtId}`） |

#### 可以不做

| # | 功能 | 原因 |
|---|---|---|
| 24 | 上传发布壁纸（选图+填信息+提交+版权声明） | 要拼新接口（`uploadWallpaper` 只是上传基地址，提交记录端点未摸清）+ 审核流程 + 版权声明（`contentOrigin/batchDeclare`）+ Altcha；手机端上传壁纸需求低，先不做；只做「我的投稿」只读列表（19）即可 |
| 25 | 打赏（详情页 appreciate） | 端点未摸清；涉及付费，第三方 App 不宜先做 |
| 26 | 桌面软件页、隐私/协议页全文 | 原站只是个入口；App 里放一行链接或静态文案即可 |
| 27 | 票据登录 | 站方后台专用，不做 |
| 28 | 浏览日志上报（`look/userClick` 等） | 站方统计用，不影响功能，不做 |
| 29 | 比例筛选 `ratioId` / `ratioVal` | 实测 `ratioId:1` 只返回 1 条，用法不明；等站方文档或再抓 JS，不硬接 |
| 30 | 旧 9 分类的主推展示 | 已被 facet 17 类覆盖；只留兼容，不再主推 |

### 接口清单（v2.0 新增要调的）

```
GET /pc/wallpaper/getFacetAll # 无参数，筛选项字典
GET /pc/wallpaper/wallpaperList # 新增明文参数 category / color / layout / mood；sortType 1–9
GET /pc/wallpaper/getTypeAll # 已有，新增取 "3" 旧色系、"2" K 数档
POST /pc/viewer/mutation/wallpaper-favorite # 加密 {wallpaperIds:[...]}，登录
POST /pc/viewer/state # 加密批量查状态 {wallpaperIds / postIds / userIds / commentIds / wallpaperCommentIds}
POST /pc/viewer/mutation/user-follow # 加密 {userIds:[...]}，登录
GET /pc/wallpaper/comment/list # {wtId, sort, size:10, cursor}
GET /pc/wallpaper/comment/replies | folded | foldHead
GET /common/file/getDownImgCount # {soType:1静态/3动态, wtId}，返回剩余次数
GET /common/file/getCroppingImg/<fileId> # 头像裁剪取图（视频取帧）
POST /pc/wallpaper/savaHandImgDown # {wtId}，头像下载记一次
GET /pc/posts/getWallpaperForumData # 匿名，社区首页汇总
GET /pc/forumBoard/list | detail {slug} | directory | today | communityToday
GET /pc/posts/view # 帖子详情
GET /pc/posts/comment/getPostsCommentList # 帖子评论
GET /pc/notify/getNtfyCount {v} | getNtfyAllCount # 未读数（我的页角标）
GET /pc/public/getQQList # QQ 群列表
GET /app/appUser/exitLogin # 退出登录改调接口
```

### 风险与注意事项

1. **密钥轮换**：AES KEY/IV 写死在 `Crypto.swift`，站方随时可能轮换；轮换后全部加密接口解密失败。v2.0 保持现有检测（解密失败中文报错+重试），并保留 `hwa1.` 检测——但报错页不再甩给用户去官网，改原生提示「接口变了，等新版」。
2. **限流**：所有 `/link` 请求继续串行、间隔 ≥1.3s（`APIThrottle` 已实现）；社区/评论/通知接口同样走节流器，别另起炉灶。
3. **登录 token 150 天**：userData cookie maxAge 150 天；401 时按现有逻辑清登录态、提示重新登录。
4. **每日 10 次**：原图下载次数是账号维度的；`getDownImgCount` 返回 -999 表示匿名；剩 0 次时站方弹任务中心，App 里改为提示「今日次数用完，明天再来（或去任务中心领次数）」。
5. **懒加载 chunk 未下载的端点**：发帖提交、以图搜图上传参数、相关合集、打赏——v2.0 不做；v2.1 做之前要先抓对应 chunk 的 JS（路由在 `rXsifMCf.js` / `CJ0VQO9T.js` 的 manifest 里，chunk 名如 issuePosts、homeViewLook 的 `Y7o9of84.js`）。
6. **rows=12 铁律**：`rows=24` 返回 400；社区列表的 `size` 参数各接口不同（评论 10、回复 20），别统一成 12。
7. **`capped` 与 2000 页**：`wallpaperList` 总页数封顶 2000，跳页输入框上限就取 `pages` 返回值。
8. **scope 过滤**：facet 的 `layout` 有 `scope: pc / mobile / all`，竖屏结果页只显示含 mobile 的版式；`category`/`color`/`mood` 都是 all，不用分。
9. **不要出现构建日期/构建号/Commit**：我的页关于区只留版本号；CI 也不再生成 `BuildInfo.generated.swift` 里的日期（或生成了也不展示）。
10. **发版节奏**：按用户长期规则——全部修完一次编译、只发一个 IPA；v2.0 的「必须有」12 项做完再编译，不要一轮一出包。

---

## 四、现有 App 源码地图（供重做时对照删改）

```
ios/Sources/HaoWallpaper/
├── APIClient.swift # 加密+限流+全部接口（复用；v2.0 往里加新接口）
├── Models.swift # WallpaperItem / CategoryItem / LoginUserData（复用；加 Facet/Comment/Forum/Post 模型）
├── Crypto.swift # AES-128-CBC（不动）
├── DownloadTrace.swift # x-hw-trace（不动）
├── AuthStore.swift # 登录态（复用；退出改调 exitLogin 接口）
├── FavoritesStore.swift # 本地收藏（保留，改名 LocalFavorites；新增 ServerFavorites）
├── AppState.swift # 旧分类+静态兜底（v2.0 改拉 getFacetAll，旧分类降级为兼容）
├── PhotoSaver.swift # 存相册（复用；头像 PNG 导出走这里）
├── HaoWallpaperApp.swift # 入口（不动）
├── BuildInfo.generated.swift # CI 生成；v2.0 不再展示其中日期/Commit
└── Views/
├── ContentView.swift # v1.0.4 ZStack 自绘 6 栏 → v2.0 改 5 tab（发现/分类/头像/社区/我的）
├── WallpaperListView.swift # 4 列表共用 → 拆成发现流 + 筛选结果页共用组件
├── WallpaperCardView.swift # 卡片（复用；加服务端收藏态爱心）
├── DetailView.swift # 详情页 → 原生重做（作者+评论+操作栏），删 WebViewSheet
├── SearchView.swift # 搜索页 → 去掉「去原站搜」WebView，加筛选
├── ProfileView.swift # 我的页 → 账号数据页重做，删官网 WebView、删构建号
├── WeChatLoginView.swift # 登录页 → 二维码本地生成（CIQRCodeGenerator），删 QRWebView
├── WebView.swift # 功能型 WebView 全部删除；只留外链用的极简版（或整个文件删除）
└── 新增：CategoryView.swift（分类页）、AvatarCropView.swift（裁剪器）、
ForumView.swift（社区首页/板块/帖子详情）、CommentsView.swift（评论区共用）、
NoticesView.swift（v2.1）、TaskCenterView.swift（v2.1）
```
