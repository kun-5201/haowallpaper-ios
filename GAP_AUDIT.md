# 哲风壁纸功能缺口审计

- 审计日期：2026-12-01
- 对照对象：网站 haowallpaper.com（Nuxt SPA，2026-12-01 当天重新拉取） vs App v2.0.0（`ios/Sources/HaoWallpaper/`，6547 行）
- 审计方法：首页 HTML → 全部 `_nuxt/*.js` 下载到 `hao_site_js/`（共 280 个文件、3.3MB），按路由 chunk 逐个提取中文文案、接口名与参数；新接口用 README 记的 AES 测试办法实测（匿名可调的已调通并记录返回结构，登录态接口只认 JS，不编参数）；再逐项对照 App 源码（grep + 通读全部 Views/Models/APIClient）。
- 报告不含任何密钥。密钥只在 `Crypto.swift` 与测试脚本里。

## 0. 结论速览

- 网站用户功能共约 **70 项**（含 18 条路由）。App v2.0.0 已覆盖或基本覆盖约 24 项，部分覆盖约 8 项，**缺失约 38 项**。
- 最大的一块缺口是**社区的「写」**：发帖、发评论/回复、点赞/收藏帖子、关注帖子、举报、板块订阅、论坛帖子列表，App 目前社区只能「看汇总」。
- 第二块是**详情页的「真数据」**：详情页不调 `getWallpaperDetails`，作者名/头像、相似推荐、相关标签、打赏入口、所属板块全是缺的；这些全是匿名可调的现成接口，一个调用就能补齐。
- 第三块是**我的页的「管」**：我的投稿（帖子/壁纸/审核中/已下架/已删除）、换头像/改资料、兑换码、打赏设置、他人主页，App 全无。
- 另有 **3 个站方限制必须写进产品决策**：① 论坛帖子列表 `getPostsList` 匿名调返回 305（需登录）；② 帖子列表、发帖、评论、任务接取/领取、兑换、打赏设置等一律要登录；③ 分享帖站方暂时发不了（日常帖、求助帖不受影响）。
- REDESIGN_PLAN.md 没提到的功能核查结论：首页轮播、活动横幅、签到、会员体系、搜索热词榜、壁纸专题/合集页——**网站上都没有**（见第 3 节）；作者榜有，在社区汇总里，App 已显示但成员点不进主页。

难度分档：**直接调现成接口** = 端点与参数已确认（多半已匿名实测调通），照 App 现有 AES 信封就能接；**要拼新接口** = 端点已知但需登录实测，或要新做上传/验证流程；**站方没给接口** = JS 里找不到对应接口，或纯展示/桌面专属。

---

## 1. 网站功能全清单（按路由 / 页面）

### 1.1 发现（homeView / mobileView，宽屏 / 竖屏 / 动态）

| 功能 | 接口 / 说明 |
|---|---|
| 壁纸列表 + 分页 | `GET /pc/wallpaper/wallpaperList`，`{page, rows:12, sortType:1–9, wpType, lbId, isFavorites}`；`rows` 必须 12，24 会 400 |
| 排序 9 档 | sortType 1 最新、2 推荐、3 昨日热门、4 近三天热门、5 上周热门、6 上月热门、7 近3月热门、8 近半年热门、9 去年热榜 |
| 筛选 facet 四组 | 分类 17 / 色系 14 / 心情 9 / 版式 15（`GET /pc/wallpaper/getFacetAll` 一类接口，App 已接） |
| 搜索 + 联想词 | `selSearchList`；搜索只能传单个 wpType，组合值会忽略搜索词返回全部 |
| 以图搜图 | `POST /pc/wallpaper/pictureSearch`（multipart `file`），返回 key 后带 `{key, previewUrl, fullImageUrl, cropRegion}` 跳搜索；支持粘贴图片 |
| 2000 页封顶提示 | `WallpaperCapBeyond`：「第 X 页超出了可翻阅范围，直接翻页最多到第 Y 页」；列表响应里有 `capped` 字段 |
| 搜索热词榜 | 无（首页/搜索页均无热搜词接口） |
| 首页轮播 / 活动横幅 / 签到 / 会员 | 无 |

### 1.2 壁纸详情（homeViewLook/:id / mobileViewLook/:id）

| 功能 | 接口 / 说明 |
|---|---|
| 详情数据 | `GET /pc/wallpaper/getWallpaperDetails/1/<wtId>`（宽屏）、`/2/<wtId>`（竖屏），无 data 参数，匿名可调（已验证）。返回 `esWallpaperDetails`（wtId、labelList）、`wallpaperRestData`、`esUserList`、`wallpaperRecommendList`、`commentCount`、`fromPosts` |
| 真实作者 | `wallpaperRestData`：`uid / userName / userImg / userBrief / fansCount / isFollow / isThis / rewardEnabled / colorName / colorCode / facets / typeName / seoTitle / shareCount / downloadedCount` |
| 相似推荐 + 相关标签 | `wallpaperRecommendList`（实测 28 条）、`labelList`；详情页标题「相似推荐」「相关标签」 |
| 评论列表 + 发评论/回复/点赞/置顶/删除/举报/折叠回复 | 列表 `GET /pc/wallpaper/comment/list`（App 已接，`?wtId&sort=hot\|new&size=10&cursor`）；发 `POST /pc/comment/create`，`data` 加密 `{source:2, objectId:wtId, content, clientRequestId, replyToId?}`，`clientRequestId` = UUID v4；点赞走 viewer mutation `comment-like`；置顶 `POST /pc/comment/pin` `{source:2, commentId, pinned}`；删除 `POST /pc/comment/delete` `{source, commentId}`；举报 `POST /pc/comment/report` `{source, commentId, typeId, content}`；折叠回复 `GET /pc/wallpaper/comment/folded`、`foldHead` `{commentId}`；举报类型 `GET /pc/report/getReportType?type=<type>`（匿名可调，已验证：违法违规/言语辱骂/色情低俗/血腥内容/恶意营销/侵犯权益/其他原因） |
| 收藏 / 关注作者 | viewer mutation `wallpaper-favorite`、`user-follow`（`contextType/contextPostId/contextWallpaperId/contextWallpaperType`）；App 已接 |
| 下载原图 | 登录后 `getCompleteUrl` 返回 dw1 一次性签名链接（5 分钟过期、仅用一次）；下载后 `GET /common/file/getDownImgCount {soType:3, wtId}`（匿名 401，需登录）；下载失败含 `3004` → 显示 Altcha；错误文案匹配 `下载.*(次数\|额度\|限制\|不足\|用完\|上限)` → 弹任务中心 |
| Altcha 人机验证 | `GET /pc/certify/challenge`、`POST /pc/certify/verify`，自定义复选框样式 |
| 打赏入口 | `wallpaperRestData.rewardEnabled===true && uid` 时显示；详情页打赏组件只是静态展示（文案 + 微信赞赏二维码，无支付接口） |
| 所属板块 | `GET /pc/forumBoard/ofWallpaper {wtId}`（明文参数，匿名可调，已验证）；板块目录 `GET /pc/forumBoard/directory`（匿名可调，已验证） |
| 设备预览 | `WallpaperDetailDevicePreviewMob/Pc`（纯展示，无接口） |
| 图片问题反馈 | `ImgIssue`（入口在详情页，提交端点未在 JS 明文里确认） |
| 下载须知 / 视频下载弹窗 / 下载拦截教程 | `UnlimitedDownloadNotice`、`VideoDownloadLinkDialog`（5 分钟一次性链接、复制链接）、`DownloadBlockedGuideDialog`（纯展示） |
| 动态壁纸使用教程 | `DynamicWallpaperGuide`（纯展示） |

### 1.3 搜索页

文本搜索 + 联想词（App 已有）；以图搜图（见 1.1）；论坛帖子搜索 `selSearchList {search}`（返回帖子联想，App 无）。

### 1.4 头像制作（headImgView）

客户端裁剪（ImgCutter 280×280、三档圆形预览、右下角「哲风壁纸」水印）；取图 `GET /common/file/getCroppingImg/<fileId>`；下载记一次 `POST /pc/wallpaper/savaHandImgDown {wtId}`；视频取帧 `getVideoReduce/`。App 头像裁剪器与此一致（导出 1024 PNG + 水印 + 记一次），已覆盖。

### 1.5 社区（wallpaperForum）

| 功能 | 接口 / 说明 |
|---|---|
| 社区汇总 | `GET /pc/posts/getWallpaperForumData`（authMode none，匿名可调），返回 `{posts, shareUsers, authorBoards, postBoards}`；App 已接 |
| 热门帖子组 / 作者榜 / 热搜标题 / 分享用户榜 | 汇总里的 `postBoards.recentHot`、`authorBoards.recentPopular`、`posts`（`{postsTitle, ptCodeId}`）、`shareUsers`；另有论坛热榜 `rb-score`（`downloads` 次下载 / `heat` 热度两种模式） |
| 帖子列表 | `GET /pc/posts/getPostsList`，`data:{jwtData: 加密 JSON}` + `random`；jwtData 内 `{page, search, sortType（默认 240）, postsType, seed, otherSort, followMode}` + `board`；排序：随机 / 最新（按发布时间）/ 新帖 / 热帖（按最后一次回应排）；筛选：日常 / 求助（postsType 1 分享 / 2 日常 / 3 求助）；**匿名调返回 305「登录的账号已过期或未登录」，需登录**（2026-12-01 实测） |
| 只看已关注（关注流） | `followMode:true` 走 `GET /pc/posts/getFollowedPostsList`（jwtData 同上，auth required）；空态文案「🌱 去关注一些有趣的发布者，开始你的订阅之旅吧～」「请先登录后再查看关注者的帖子」 |
| 热门帖子侧栏 | `GET /pc/posts/getHotPostList`（无参数，匿名可调，已验证：10 条 `{postsTitle, ptCodeId}`） |
| 发帖（发布 / 求助） | `POST /pc/posts/issuePosts`，加密 `data`，authMode required；postsType 1 分享 / 2 日常 / 3 求助（0 为未选）；originType 1 原创 / 2 二创转载；标题必填 5–25 字；每帖最多 12 张壁纸，帖子配图最多 5 张；横屏壁纸最低分辨率 1920x844；上传超时图片 120 秒 / 视频 600 秒；每张壁纸关键词上限 6 个；草稿存本地 JSON `{version:1, revision:1, data}`；求助帖分支 `fromHelpIssue {ptId, wallpaperData}`；站方条件限制：**分享帖暂时发不了，日常帖、求助帖不受影响**；发帖前有账号社区限制状态检查（「社区功能暂时受限」） |
| 上传发布壁纸 | `POST /common/file/uploadWallpaper`（multipart FormData，字段名 `file`，header 带 token）；另有 `uploadImg`、`previewFileImg/`、`getVideoReduce/` |
| 板块列表 / 板块页 / 板块目录 | `GET /pc/forumBoard/list`、`detail`（App 已接）、`directory`（匿名可调，已验证）；板块页含封面/介绍/帖子数/今日新增/关注数/子板块/**该板块的帖子列表** |
| 板块订阅 | 订阅 `POST /pc/forumBoard/follow`、取消 `POST /pc/forumBoard/unfollow`（参数疑似加密 `{board: slug}`，同 `seen` 的形状，需登录实测）；状态 `GET /pc/forumBoard/viewer {board}`（auth required）；我的订阅 `GET /pc/forumBoard/me`（auth required）；已读标记 `POST /pc/forumBoard/seen`（加密 `{board}`，auth required）；自动匹配确认 `POST /pc/forumBoard/autoMatch/ack`；头像悬浮卡「我订阅的板块」 |
| 今日数据 | `GET /pc/forumBoard/communityToday`（匿名疑似可调）、`GET /pc/forumBoard/today`（auth required）、`GET /app/appUser/getUserPostsData`（auth required，本人帖子数据） |

### 1.6 帖子详情（forumDetails/:id）

| 功能 | 接口 / 说明 |
|---|---|
| 帖子数据 | `GET pc/posts/getPostsDetails`，`data:{codeId}`（明文参数），返回 `{postsDTO, repUserPostsDataDTO, repUserTopWapDTO}`；App 只建模了 `postsDTO`，另两项注明「形状未实测，不建模」 |
| AI 介绍 | `ForumPostAiIntro`「内容速览」（App 已有） |
| 帖子点赞 / 收藏 / 关注作者 | viewer mutation `post-like` / `post-favorite` / `user-follow`（App 有 mutation 通道，未接按钮）；`postsData` 里 `isLike / isFavor / isFollow / pin / downloads / downloads7d / lookCount / commentCount` 均已解进模型 |
| 关注帖子 | `ForumBoardForumDetailWatch`（关注帖子开关，提交端点未在 JS 明文里确认） |
| 写评论 / 收起输入框 | 帖子评论 `POST /pc/posts/comment/userComment`，加密 `{postsId, content, clientRequestId}`；回复 `POST /pc/posts/comment/answerComment`，加密 `{dadId, content, clientRequestId}`；列表 `POST /pc/posts/comment/getPostsCommentList`，加密 `{dataId, commentIds:[]}`（App 已接，只读） |
| 举报帖子 / 评论 | `GET /pc/report/getReportType` + `POST /pc/report/userReport`，加密 `{soType, typeId, postsId, commentId, content}`；评论举报走 `POST /pc/comment/report` |
| 求助帖帮助流 | 「给自己的求助帖传图」「上传壁纸，帮 TA 找到想要的图」；获助壁纸列表（近 7 天，「获助壁纸如下」「共 N 张」）；`postsData.helpImgData`（App 未建模）；「这组壁纸一共被下载 N 次」 |
| 作者其他帖子 / 热门壁纸 | `repUserPostsDataDTO` / `repUserTopWapDTO`（App 未建模）；「近期热贴」侧栏（`getHotPostList`） |
| 帖子浏览记一次 | `POST /pc/posts/view {detailPostId, impressionPostIds:[]}`（App 已接） |

### 1.7 用户主页（userProfile/:id）

- `GET /app/appUser/getUserProfileData`，`data` = 加密后的 uid（裸 JSON），**匿名可调，已验证**。返回 `{address, fansList, favoritesList, followList, isFollow, isThis, likeList, repUserCount {downloadedCount, fansCount, followCount, likeCount, lookCount, postsCount, shareCount}, rewardEnabled, userBgImg, userBrief, userImg, userName}`。
- 该用户的壁纸：`GET /pc/wallpaper/getUserWallpaperPageV2`，加密 `{page, uid}`，**匿名可调，已验证**（`{list, page, pageSize, pages, total}`）；旧版 `GET /pc/wallpaper/getUserWallpaperList` 同参数，返回数组（已验证）。
- 功能：更换背景/头像、关注/粉丝、发贴、审核中/已下架/已删除/已发布的分享图、删除分享图（`deleteMyWallpaper(wtId)`）、打赏设置、资料信息/资料设置、软件授权（桌面）、登录设备、壁纸推荐、精选；隐私设置可致列表不可见；待审核 `pendingStatus==='auditing'` 显示「审核中的分享图」。

### 1.8 我的（登录后个人中心）

登录区（头像/昵称/今日下载额度/待领奖励）、站方收藏、本地收藏、消息通知（角标）、任务中心、QQ 群、关于、退出登录——App 我的页已有其中一部分。网站另有：**我的帖子/我的壁纸/审核中/已下架/已删除管理**（`getUserPostsData`）、**个人资料设置**（昵称/简介/头像/背景图/隐私）、**换头像**（`POST /common/file/uploadHeadImg` multipart + `GET /common/file/profileImageQuota`）、**兑换码**（`POST /pc/public/convert {code}` 明文，auth required，成功返回 1；抖音视频链「抖音（不定期抽奖赠送兑换码）」）、**打赏设置**（打赏页系统）、**登录设备**（WebSessionComp，端点未确认）、**软件授权**（桌面专属）。

### 1.9 消息通知

- `NotifyComp`：6 个 tab——评论/回复（commentCount）、点赞/收藏（likeCount）、新增粉丝（fineCount）、收到帮助（helpCount）、我的通知（mineCount）、系统公告（systemCount），未读红点/角标。
- 端点：`getNtfyCount`（App 已接，`{v:""}`）、`getPostsList {page, type, v}`（通知列表）、`lookNtfy`（标已读）、个人通知 `userNotice/pulse|list|markRead`。

### 1.10 任务中心（活动中心）

- 组件 `TaskCenterDialog`，三 tab：**活动列表 / 待领取（含 pendingClaimTotal 角标）/ 领取记录**。
- 列表 `GET /pc/userTask/getTaskCenter`（返回 `{tasks}` 或加密字符串）；任务字段：`taskId / title / description / periodLabel / autoClaim（1=自动到账，否则手动领取）/ rewardAmount / rewardType（DOWNLOAD_COUNT=下载额度、POINTS=点数、VIP_DAYS=天会员、WALLPAPER_QUOTA=张壁纸券）/ rewardValidDays（null=永久有效、0=仅当日有效、N=N 天内有效）/ periodType（1 今日、2 本周、3 本月、4 累计）/ targetCount / dailyLimit / completedInPeriod / currentCount / pendingClaimCount / requirePreClaim / acceptanceStatus / reachedDailyLimit`。
- 接取 `POST /pc/userTask/acceptTask`，`data` 为加密后的裸 JSON 数字 taskId；领取 `POST /pc/userTask/claim`，`data` 为加密后的裸 JSON 数字 logId（成功提示「领取成功，获得 X <奖励名>」）；待领取 `GET /pc/userTask/getPendingClaims`；记录 `GET /pc/userTask/getRewardHistory {page, rows}`（记录项 `{logId, title, rewardValidDays, completedTime, rewardAmount, rewardType, status}`，来源 TASK=活动领取、ADMIN_GRANT=管理员补发、COMPENSATE=系统补偿）。
- App 现状：只读列表，且解析键与真实字段不完全对得上（真实字段是 `title`/`description`/`rewardAmount`+`rewardType`/`acceptanceStatus`；App 找的是 `title/name`、`desc/description`、`reward`、`status/state`，奖励与状态文案解析不到）。

### 1.11 打赏页系统

- `GET /pc/reward/page/<slug>`、`/pc/reward/my`、`/pc/reward/save`、`/pc/reward/delete`、`POST /pc/reward/uploadImg`；支付渠道 wechat / alipay / qq / unionpay / other；用户主页有「打赏设置」入口。
- 详情页打赏只是静态展示（见 1.2），与这套打赏页系统是两回事。

### 1.12 桌面软件（softwareDetails，桌面专属，iOS 不做）

- `GET /pc/public/getAppPrice`（无参数，匿名可调，已验证：`appPrice 29.0 / appOriginalPrice 29.0 / saleEnabled true / salePausedMessage null`）、`GET /pc/public/isActivateAuth`（auth required）、`PayDialog`：`/pc/user/pay/getOrderStatus`、`/pc/user/pay/payWrapOrder`；停售提示 `pausedMessage`；`loginFromSoftwarePurchase` 状态。
- 另有桌面专属弹窗：`FaqDialog`（安装/动态壁纸/Mac 锁屏等疑难解答）、`VersionUpdateLogDialog`（软件更新日志）、`SoftwareUserEntry/SpecCard/GuideDialog/PreviewCarousel`。

### 1.13 其他

- 客服：`CustomerServiceDialog`「联系客服」（人工客服在线时间：工作日 10–20 点，节假日 14–20 点；无接口，展示/外链类）。
- 微信公众号：`WxIssue`「搜索并关注『哲风壁纸』公众号」。
- 微信登录引导：`WechatLoginGuide`（登录态切换提示等；App 已用本地二维码实现登录，无 WebView）。
- 头像悬浮卡：`HeaderAvatarHoverCard`（关注/粉丝/获赞/获载、今日下载额度、待领奖励、「我订阅的板块」、帖子/收藏、**低功耗模式 / 标签页模式**两个本地开关、退出登录；桌面软件授权用户显示「今日下载不限次数」）。
- 隐私 / 协议页：`commentView` 路由是**用户协议静态页**（生效 2023-10-20，最近修改 2025-9-12），不是评论页；另有 `privacyView`、`softwareAgreement`、`softwarePrivacy`、`communityGuidelines`、`safeguard` 静态页。
- 内容来源批量声明：`OriginBatchEntry/Panel/Icon/Tag`（发帖时的来源声明流程，端点未单独确认，随 issuePosts 走）。
- 帖子浏览、举报等见 1.5 / 1.6。

---

## 2. 缺口清单（网站有、App 没有，或 App 有但不一致）

### P0 —— 核心功能缺失（用户点名要盯的项目大都在此）

**G1 壁纸详情发评论 / 回复 / 点赞**
- 网站：详情页评论区「聊聊这张壁纸…」，登录后才能评论/回复；点赞、置顶、删除、举报、折叠回复全套。
- 接口：发 `POST /pc/comment/create`（加密 `{source:2, objectId, content, clientRequestId=UUID, replyToId?}`）；点赞 viewer mutation `comment-like`；置顶 `POST /pc/comment/pin`；删除 `POST /pc/comment/delete`；举报 `POST /pc/comment/report` + `GET /pc/report/getReportType`；折叠回复 `GET /pc/wallpaper/comment/folded`、`foldHead`。
- App 现状：`CommentsView` 只读列表（热门/最新切换、cursor 翻页、回复缩进显示、置顶标、点赞数仅展示），文件内注释写明发评论框「是 v2.1 的事」。
- 难度：**直接调现成接口**（与现有 AES 信封同形，`clientRequestId` 就是 UUID）。

**G2 帖子发评论 / 回复**
- 网站：帖子详情「写评论 / 收起输入框」，登录后才能评论/回复。
- 接口：`POST /pc/posts/comment/userComment`（加密 `{postsId, content, clientRequestId}`）；回复 `POST /pc/posts/comment/answerComment`（加密 `{dadId, content, clientRequestId}`）。
- App 现状：`PostDetailView` 评论只读（调 `getPostsCommentList`）。
- 难度：**直接调现成接口**。

**G3 帖子点赞 / 收藏按钮**
- 网站：帖子详情有点赞/收藏按钮，状态实时变。
- 接口：viewer mutation `post-like` / `post-favorite`（请求体 `{id, active, clientMutationId}`，响应校验 `{id, active, changed, count}`；App 的 `mutateViewer` 与之一致，已实测格式）。
- App 现状：`PostDetailView` 只展示浏览/下载/点赞/收藏数，无按钮；`PostData` 模型里 `isLike / isFavor` 已解出但没用上。
- 难度：**直接调现成接口**（通道现成，只缺按钮）。

**G4 发帖（发布 / 求助）**
- 网站：社区首页右上角「发布/求助」；发帖页含类型（分享/日常/求助）、原创/二创、标题、壁纸、配图、关键词、草稿。
- 接口：`POST /pc/posts/issuePosts`（加密 `data`，auth required）；标题 5–25 字；每帖最多 12 张壁纸、配图最多 5 张；横屏壁纸最低 1920x844；上传超时图片 120 秒 / 视频 600 秒；关键词每张上限 6 个；草稿本地 JSON；求助帖 `fromHelpIssue {ptId, wallpaperData}`；**分享帖站方暂时发不了**。
- App 现状：无入口、无页面。
- 难度：**要拼新接口**（发帖体 + multipart 上传 + 草稿 + 社区限制状态前置检查，需登录实测）。

**G5 上传发布壁纸**
- 网站：发帖/求助帮助流程里上传壁纸（`POST /common/file/uploadWallpaper`，multipart `file` + token header；视频走 `getVideoReduce/`，预览 `previewFileImg/`）。
- App 现状：无上传入口。
- 难度：**要拼新接口**（multipart 上传流程需登录实测）。

**G6 以图搜图**
- 网站：搜索页图片上传入口，支持粘贴图片；`POST /pc/wallpaper/pictureSearch`（multipart）返回 key，后带 `{key, previewUrl, fullImageUrl, cropRegion}` 跳搜索。
- App 现状：`SearchView` 只有文本框 + 联想词，无图片入口。
- 难度：**要拼新接口**（上传端点已知；拿 key 后的检索参数未完全确认，需再查搜索页跳转逻辑）。

**G7 消息通知页**
- 网站：通知中心 6 个 tab（评论/回复、点赞/收藏、新增粉丝、收到帮助、我的通知、系统公告），未读红点/角标。
- 接口：`getNtfyCount`（App 已有）、通知列表 `getPostsList {page, type, v}`、`lookNtfy`、个人通知 `userNotice/pulse|list|markRead`。
- App 现状：我的页只显示未读数角标（登录且 >0 才显示），点按无页面，注释写明「通知列表页是 v2.1 的事」。
- 难度：**直接调现成接口**（列表端点已知，需登录实测）。

**G8 任务中心完整版（接取 / 领取 / 待领取 / 记录）**
- 网站：三 tab（活动列表 / 待领取 / 领取记录）；进度按 `periodType`（今日/本周/本月/累计）与 `targetCount/dailyLimit/completedInPeriod/currentCount` 算；`autoClaim=1` 自动到账否则手动领取；奖励文案按 `rewardType`（下载额度/点数/天会员/壁纸券）与 `rewardValidDays` 生成。
- 接口：接取 `POST /pc/userTask/acceptTask`（加密裸数字 taskId）；领取 `POST /pc/userTask/claim`（加密裸数字 logId）；待领取 `GET /pc/userTask/getPendingClaims`；记录 `GET /pc/userTask/getRewardHistory {page, rows}`；列表 `GET /pc/userTask/getTaskCenter`。
- App 现状：`TaskCenterView` 只读列表，无接取/领取按钮、无 tab、无进度、无奖励文案；且解析键对不上真实字段（真实是 `rewardAmount`+`rewardType` / `acceptanceStatus`，App 找的是 `reward` / `status` 字符串，奖励与状态解析不到）。
- 难度：**直接调现成接口**（端点与字段已从 JS 确认，需登录实测）。

**G9 我的投稿管理（我的帖子 / 我的壁纸 / 审核 / 下架 / 删除）**
- 网站：用户主页/我的页有发贴、审核中/已下架/已删除/已发布的分享图，支持删除分享图。
- 接口：`GET /app/appUser/getUserPostsData`（auth required，本人帖子数据）；`deleteMyWallpaper(wtId)`、`deleteMyPosts`；待审核 `pendingStatus==='auditing'`。
- App 现状：无入口、无页面。
- 难度：**直接调现成接口**（删除端点名已确认，完整路径/参数需登录实测）。

**G10 他人主页（userProfile/:id）**
- 网站：点作者头像/名字进主页：背景图、头像、昵称、简介、关注/粉丝/获赞/获载/发布/分享数、该用户的壁纸列表、打赏设置、关注按钮。
- 接口：`GET /app/appUser/getUserProfileData`（加密 uid，**匿名可调，已验证**）；`GET /pc/wallpaper/getUserWallpaperPageV2 {page, uid}`（**匿名可调，已验证**，`{list, page, pageSize, pages, total}`）；关注走 viewer mutation `user-follow`（contextType 2）。
- App 现状：无主页页；详情页/帖子详情/作者榜的作者名都不可点。
- 难度：**直接调现成接口**（两个主接口均已匿名实测调通）。

**G11 换头像 / 改资料**
- 网站：资料设置（昵称/简介/头像/背景图/隐私设置）；换头像走上传。
- 接口：`POST /common/file/uploadHeadImg`（multipart，格式校验）；`GET /common/file/profileImageQuota`；背景图更换入口在主页（端点未单独确认）。
- App 现状：我的页只显示头像与昵称，无改资料入口；头像裁剪器是「做一张头像图存相册」，不是「换站方头像」，两回事。
- 难度：**要拼新接口**（上传流程 + 资料字段需登录实测）。

**G12 相关推荐 / 相似推荐 + 相关标签**
- 网站：详情页「相似推荐」区 + 「相关标签」。
- 接口：`getWallpaperDetails` 返回的 `wallpaperRecommendList`（实测 28 条）与 `labelList`（实测 11 个标签）。
- App 现状：`DetailView` 不调 `getWallpaperDetails`，无推荐区、无标签。
- 难度：**直接调现成接口**（G13 的调用一次补齐）。

**G13 详情页真实作者信息**
- 网站：详情页显示真实作者名、头像、简介、粉丝数、关注态、打赏入口。
- 接口：`getWallpaperDetails` 的 `wallpaperRestData`（`uid/userName/userImg/userBrief/fansCount/isFollow/isThis/rewardEnabled`，已验证）。
- App 现状：显示「作者」+ userId 前 8 位 + 占位图；关注按钮「未登录/无关注态/作者是自己时隐藏」是 v2.0 已知的降级。
- 难度：**直接调现成接口**（与 G12 同一个调用）。

**G14 所属板块（壁纸详情）**
- 网站：详情页显示壁纸所属板块。
- 接口：`GET /pc/forumBoard/ofWallpaper {wtId}`（明文参数，**匿名可调，已验证**）；帖子详情的所属板块 App 已有（`PostDetailView` 的 chips）。
- App 现状：`DetailView` 无。
- 难度：**直接调现成接口**。

**G15 打赏**
- 网站：两套。(1) 详情页打赏入口（`rewardEnabled===true && uid` 时显示）：静态文案 + 微信赞赏二维码，无支付接口。(2) 打赏页系统：`GET /pc/reward/page/<slug>`、`/my`、`/save`、`/delete`、`POST /pc/reward/uploadImg`，渠道 wechat/alipay/qq/unionpay/other；用户主页「打赏设置」。
- App 现状：无。
- 难度：**要拼新接口**（详情页静态展示可直接做；打赏页系统需登录实测）。

**G16 Altcha 人机验证**
- 网站：下载失败含 `3004` → 显示 Altcha 复选框验证，通过后重试下载。
- 接口：`GET /pc/certify/challenge`、`POST /pc/certify/verify`。
- App 现状：无 Altcha；下载失败只显示错误文案。
- 难度：**要拼新接口**（challenge/verify 流程未实测）。

**G17 下载次数用完 → 任务中心弹窗**
- 网站：下载错误文案匹配下载次数/额度/限制/不足/用完/上限 → 弹任务中心弹窗；下载后 `GET /common/file/getDownImgCount {soType:3, wtId}` 刷新剩余次数（匿名 401，需登录）。
- App 现状：无此联动；我的页只显示剩余次数；详情页文案残留「原图 4K 需在原站登录后下载」。
- 难度：**直接调现成接口**（错误文案匹配 + 已有任务中心页；`getDownImgCount` 的 soType 与 App 现有 `fetchDownCount(soType:1)` 的区别需登录实测确认）。

**G18 QQ 群**
- 网站：`QqIssue`（状态/群号/加入）。
- App 现状：`QQListView` 已有（群名/状态/群号/加群外链）。✅ 无缺口。

**G19 板块订阅**
- 网站：板块页「订阅板块 / 取消订阅板块」按钮；头像悬浮卡「我订阅的板块」列表。
- 接口：`POST /pc/forumBoard/follow` / `unfollow`（参数疑似加密 `{board: slug}`）；`GET /pc/forumBoard/viewer {board}`；`GET /pc/forumBoard/me`；`POST /pc/forumBoard/seen`（加密 `{board}`）。
- App 现状：`BoardView` 无订阅按钮；我的页无订阅列表。
- 难度：**直接调现成接口**（follow/unfollow 参数需登录实测确认）。

**G20 板块帖子列表**
- 网站：板块页下方是该板块的帖子列表。
- 接口：`getPostsList` + `board` 参数（见 G21）。
- App 现状：`BoardView` 只有封面/介绍/帖子数/今日新增/关注数/子板块网格，**无帖子列表**。
- 难度：**直接调现成接口**（但列表需登录，见 G21 的 305 限制）。

**G21 论坛帖子列表（排序 / 筛选 / 搜索 / 关注流 / 发帖入口）**
- 网站：社区首页核心就是帖子列表：排序（随机/最新/新帖/热帖）、筛选（日常/求助）、只看已关注、搜索框（占位「简约、插画、动漫...」）、右上角「发布/求助」。
- 接口：`GET /pc/posts/getPostsList`（jwtData `{page, search, sortType（默认 240）, postsType, seed, otherSort, followMode}` + `board` + `random`）；关注流 `GET /pc/posts/getFollowedPostsList`；论坛搜索 `selSearchList {search}`。
- App 现状：`ForumView` 只有汇总四块（热门帖子组/作者榜/热搜标题/板块入口），**无帖子列表、无排序筛选、无搜索、无发帖入口**。
- 难度：**直接调现成接口**，但有一个站方限制：**`getPostsList` 匿名调返回 305（需登录）**，2026-12-01 实测；匿名进社区只能看汇总，帖子列表要登录后才能看。
- 难度补充：发帖入口见 G4。

**G22 作者榜可点 + 分享用户榜**
- 网站：作者榜成员点按进主页；汇总里另有 `shareUsers`（分享用户榜）。
- App 现状：`ForumHome` 模型已解出 `shareUsers`，但 `ForumView` 不渲染；作者榜「纯展示不跳转」（文件注释原话）。
- 难度：**直接调现成接口**（数据已在手里，只缺 UI；跳转目标是 G10 的主页）。

**G23 帖子详情：作者其他帖子 / 热门壁纸 / 求助帮助流 / 关注帖子 / 举报**
- 网站：`getPostsDetails` 返回的 `repUserPostsDataDTO`（作者其他帖子）、`repUserTopWapDTO`（作者热门壁纸）；求助帖「获助壁纸如下（近 7 天）」「给自己的求助帖传图」「这组壁纸一共被下载 N 次」；「关注帖子」开关；举报入口（类型 1）。
- 接口：`repUser*` 随 `getPostsDetails` 一起返回；举报 `GET /pc/report/getReportType` + `POST /pc/report/userReport`；关注帖子端点未在 JS 明文里确认。
- App 现状：`PostDetailResponse` 只建模 `postsDTO`，另两项注明「形状未实测，不建模」；无求助帮助流、无关注帖子、无举报入口。`PostData` 里 `downloads/downloads7d` 已解出但未展示。
- 难度：**直接调现成接口**（`repUser*` 形状需一次实测确认；关注帖子端点需再查）。

**G24 帖子详情：举报评论 / 删除自己的评论 / 评论置顶**
- 网站：评论区有举报（登录后才能举报）、删除、置顶操作。
- 接口：举报评论 `POST /pc/comment/report`；删除 `POST /pc/comment/delete {source, commentId}`（source 1=帖子？/2=壁纸，待确认）；置顶 `POST /pc/comment/pin`。
- App 现状：无。
- 难度：**直接调现成接口**（`source` 取值需登录实测确认）。

### P1 —— 重要但非核心

**G25 兑换码**
- 网站：我的页/个人中心「兑换码」入口，输入兑换码为账号兑换；页内链抖音视频（不定期抽奖赠送兑换码）。
- 接口：`POST /pc/public/convert`，`{code}` **明文**（不加密），auth required，成功返回 1。
- App 现状：无入口。
- 难度：**直接调现成接口**。

**G26 设置里的其他项**
- 网站：头像悬浮卡「低功耗模式 / 标签页模式」两个本地开关；用户主页资料设置里的隐私设置（列表可见性）；登录设备管理（`WebSessionComp`）；软件授权（桌面专属）。
- App 现状：无设置页；只有关于（版本 2.0.0）、声明、退出登录。
- 难度：**站方没给接口**（低功耗/标签页是本地偏好，无接口；隐私设置与登录设备的提交端点未在 JS 明文里确认）。

**G27 客服 / 微信公众号**
- 网站：`CustomerServiceDialog` 联系客服（人工在线时间：工作日 10–20 点，节假日 14–20 点）；`WxIssue` 搜索并关注「哲风壁纸」公众号。
- App 现状：只有 QQ 群（问题反馈）。
- 难度：**站方没给接口**（纯展示/外链，无接口可接）。

**G28 详情页设备预览 / 图片问题反馈 / 下载须知**
- 网站：设备预览（手机/电脑 mockup 预览）、图片问题反馈入口、下载额度使用须知、视频下载弹窗（5 分钟一次性链接）、下载拦截解决教程。
- App 现状：无。
- 难度：**站方没给接口**（纯展示类；图片问题反馈的提交端点未在 JS 明文里确认）。

**G29 2000 页封顶提示**
- 网站：翻到第 2000 页附近显示「第 X 页超出了可翻阅范围，直接翻页最多到第 Y 页；想看更深处的壁纸，换个分类、色系或排序就能找到」。
- App 现状：`WallpaperListView` 按 `totalPages` 一直翻，无封顶提示；列表响应里的 `capped` 字段未使用。
- 难度：**直接调现成接口**（`capped` 字段已在响应里，只缺提示 UI）。

**G30 搜索页：论坛帖子搜索**
- 网站：论坛搜索框用 `selSearchList {search}` 返回帖子联想。
- App 现状：`SearchView` 只搜壁纸（联想词 + 列表），无帖子搜索。
- 难度：**直接调现成接口**。

### P2 —— 可不做 / 桌面专属

**G31 桌面软件购买 / 激活（softwareDetails）**
- 网站：桌面软件详情页、价格、购买支付、激活验证、停售提示。
- 接口：`GET /pc/public/getAppPrice`（已验证：29 元）、`GET /pc/public/isActivateAuth`、`/pc/user/pay/getOrderStatus`、`/pc/user/pay/payWrapOrder`。
- App 现状：无。**桌面专属，iOS 不做**（用户只要求壁纸站功能复刻，桌面软件不在 iOS 范围内；但价格接口是现成的，万一要做展示页可直接调）。

**G32 桌面专属弹窗**
- `FaqDialog`（安装/动态壁纸/Mac 锁屏疑难解答）、`VersionUpdateLogDialog`（软件更新日志）、软件页 `PreviewCarousel` 等。**桌面专属，iOS 不做**。

**G33 协议 / 静态页**
- 网站：用户协议（`commentView` 路由，生效 2023-10-20）、隐私政策、软件协议、社区规范、安全保障。
- App 现状：我的页只有一段声明文字，无协议页。
- 难度：**直接调现成接口**（静态页内容在 JS chunk 里，可直接原生排版；或复用站方文本）。

---

## 3. REDESIGN_PLAN.md 没提到的功能核查结论

逐项核查用户点名的「比如」清单与相关疑似功能，结论以 2026-12-01 当天拉取的 280 个 JS 文件为准：

| 功能 | 网站上有没有 | 结论 |
|---|---|---|
| 首页轮播 / 横幅 | 没有 | 首页 chunk 里的 `banner` 只是响应式图片 sizes 配置；`carousel` 只在桌面软件页（`SoftwarePreviewCarousel`）。首页就是列表 + 筛选 + 排序，无轮播 |
| 活动横幅 | 没有 | 「活动」只出现在两处：`活动中心 - 参与活动获得下载次数等奖励`（即任务中心，见 1.10）与头像悬浮卡的待领奖励；无活动横幅、无活动列表页 |
| 签到 | 没有 | 全站 JS 搜 `签到/checkIn` 0 个文件 |
| 会员体系 | 没有 | 「会员」只出现在桌面软件协议文本与任务奖励类型 `VIP_DAYS`（天会员）；「VIP」命中全是 base64 图片误报；壁纸站无会员系统、无会员页、无充值入口 |
| 搜索热词榜 | 没有 | 首页与搜索页均无热搜词接口；最接近的是社区「热搜标题」（帖子标题榜，App 已有）与论坛热榜（`rb-score`，下载/热度两种模式，App 未渲染分数） |
| 壁纸专题 / 合集页 | 没有独立合集页 | 最接近的是「相似推荐」（详情页 `wallpaperRecommendList`，见 G12）与板块（`forumBoard`，见 G20）；无专题路由、无合集路由 |
| 作者榜 | 有 | 社区汇总 `authorBoards.recentPopular`；App 已显示，但成员点不进主页（见 G22）；论坛热榜另有按下载/热度排的 `rb-score`，App 未渲染 |
| 论坛热榜分数 | 有 | 热搜标题行右侧带分数（`downloads` 次下载 / `heat` 热度）；App 热搜标题只显示排名 + 标题，无分数 |
| 2000 页封顶 | 有 | 见 G29 |
| 桌面软件 | 有 | 桌面专属，见 G31/G32 |

---

## 4. 已验证接口（2026-12-01 实测，匿名 token）

用 README 的 AES 测试办法（openssl AES-128-CBC），请求间隔 ≥1.5s，User-Agent 为 iPhone。全部 HTTP 200 除外注明。

| 接口 | 结果 | 关键返回结构 |
|---|---|---|
| `GET /pc/wallpaper/wallpaperList`（sortType 3, wpType "1", page 1, rows 12） | ✅ 200 | `list[0].wtId=19886923996812160`，字段含 `type/userId/fileId/labelList/downCount/favorCount/thumbPath/previewPath/thumbTiers` |
| `GET /pc/wallpaper/getWallpaperDetails/1/19886923996812160` | ✅ 200 | 顶层 `{commentCount, esUserList(6), esWallpaperDetails, fromPosts, previewPath, thumbPath, wallpaperRecommendList(28), wallpaperRestData}`；`wallpaperRestData` 含 `uid/userName/userImg/userBrief/fansCount/isFollow/isThis/rewardEnabled/colorName/colorCode/facets/typeName/seoTitle/shareCount/downloadedCount`；`labelList` 11 个标签 |
| `GET /pc/posts/getHotPostList` | ✅ 200 | 10 条 `{postsTitle, ptCodeId}` |
| `GET /pc/posts/getPostsList?jwtData=<加密>` | ❌ HTTP 305 | `{"status":305,"msg":"登录的账号已过期或未登录"}`——**需登录**（jwtData 形状本身已被站方接受到鉴权这一步） |
| `GET /app/appUser/getUserProfileData`（加密 uid `1952937947615600641`） | ✅ 200 | `{address, fansList, favoritesList, followList, isFollow, isThis, likeList, repUserCount {downloadedCount 161498, fansCount 126, followCount 0, likeCount 112, lookCount 148221, postsCount 22, shareCount 26}, rewardEnabled, userBgImg, userBrief, userImg, userName:"H"}` |
| `GET /pc/wallpaper/getUserWallpaperPageV2 {page:1, uid}` | ✅ 200 | `{list, page:1, pageSize, pages:3, total:26}` |
| `GET /pc/wallpaper/getUserWallpaperList {page:1, uid}`（旧版） | ✅ 200 | 数组，项含 `fileId`、`labelList`（`{id, labelName}` 对象数组） |
| `GET /pc/report/getReportType?type=1`（明文参数） | ✅ 200 | 7 类：`{tabName, typeId}`（违法违规 12、言语辱骂 13、色情低俗 2、血腥内容 3、恶意营销 4、侵犯权益 5、其他原因 6） |
| `GET /pc/public/getAppPrice` | ✅ 200 | `{appPrice:29.0, appOriginalPrice:29.0, isDiscount:false, saleEnabled:true, salePausedMessage:null}` |
| `GET /pc/forumBoard/ofWallpaper?wtId=19886923996812160`（明文参数） | ✅ 200 | `{boards:[]}`（该壁纸不属于任何板块；端点本身通） |
| `GET /pc/forumBoard/directory` | ✅ 200 | `{list:[{id, slug, kind, name, subtitle, coverFileId, coverTiers, workType, posts, todayNew}]}` |
| `GET /common/file/getDownImgCount?soType=3&wtId=…` | ❌ HTTP 401 | `{"status":401,"msg":"（未授权 - 2s）"}`——需登录 |

补充说明：
- `getPostsDetails`（`{codeId}` 明文）、`getWallpaperForumData`、`getPostsCommentList`、`wallpaper/comment/list`、`selSearchList`、`forumBoard/list/detail`、`getNtfyCount`、`exitLogin`、`mutateViewer` 等 App 已在用的接口不在此表重复验证。
- `getWallpaperDetails` 的 `esUserList[0]` 只有 `{fwList, id, userImg, userName}`，没有 `uid` 字段；取作者 uid 要用 `wallpaperRestData.uid`（实测 `1952937947615600641`）。
- 兑换码 `POST /pc/public/convert` 的 `data:{code}` 是**明文**（不加密），与大多数接口不同。

## 5. 未确认 / 需登录实测（写报告时尚未查清的）

1. **登录态接口一律未实测**：`issuePosts`、`uploadWallpaper`/`uploadImg`/`uploadHeadImg`、`comment/create`、`userComment`/`answerComment`、`acceptTask`/`claim`/`getPendingClaims`/`getRewardHistory`、`reward/my`/`save`/`delete`、`convert`、`getFollowedPostsList`、`getUserPostsData`、`deleteMyWallpaper`/`deleteMyPosts`、`lookNtfy`、`userNotice/*`、`forumBoard/follow`/`unfollow`/`viewer`/`me`/`seen`、`getDownImgCount`（soType 3）。端点与参数形状已从 JS 确认，**需登录后实测**，不要直接照抄进生产代码。
2. **关注帖子**（`ForumBoardForumDetailWatch`）的提交端点未在 JS 明文里确认。
3. **图片问题反馈**（`ImgIssue`）的提交端点未在 JS 明文里确认。
4. **登录设备**（`WebSessionComp`）与**隐私设置**（`SetUpComp`）的提交端点未在 JS 明文里确认。
5. **`getPostsList` 的 `sortType` 默认值 240** 的具体含义未确认（只知是论坛列表默认排序）；`random` 参数（随机模式的 nonce）未确认生成方式。
6. **`repUserPostsDataDTO` / `repUserTopWapDTO` / `helpImgData`** 的形状未实测（App 明确未建模）。
7. **以图搜图拿 key 后的检索调用**未完全确认（组件带 `{key, previewUrl, fullImageUrl, cropRegion}` 跳搜索页，后续参数需再查）。
8. **`comment/delete` 的 `source` 取值**（1=帖子？/2=壁纸？）未确认；`getDownImgCount` 的 `soType`（App 用 1，站方下载后刷新用 3）区别未确认。
9. **`RewardEntry`（`TeKCH9GT.js`）** 无中文串、无接口，作用未知。
10. **「活动」在 `22kjVP2U.js` / `Cn-mI0AQ.js` 的所指已确认**：就是任务中心（活动中心），不是独立活动页。

## 6. 附：App v2.0.0 已覆盖清单（简表，供对照）

- 发现：宽屏/竖屏/动态三段、搜索框、快捷筛选（分类+颜色前 6）、排序 9 档、facet 四组（17 类/14 色/9 心情/15 版式）、列表分页、下拉刷新。
- 分类页：四组 facet 全量 + 版式按 group 分组。
- 搜索页：文本搜索、联想词、宽屏/竖屏范围切换、翻页。
- 详情页：原图下载（登录后一次性链接）、收藏（服务端+本地）、关注作者（按钮）、评论只读列表（热门/最新、翻页、回复缩进、置顶标）、剩余次数显示（我的页）。
- 头像页：裁剪器（拖动/缩放、三档圆形预览、水印、导出 1024 PNG、`savaHandImgDown` 记一次）；登录二维码本地生成（无 WebView）。
- 社区页：汇总四块（热门帖子组/作者榜/热搜标题/板块入口）、帖子详情（标题/作者/图片/全屏看图/数据行/AI 介绍/正文/所属板块 chips/评论只读）、板块列表/板块页（封面/介绍/子板块）、帖子浏览记一次。
- 我的页：登录（微信扫码）、今日剩余下载次数、站方收藏、本地收藏、消息未读角标、任务中心（只读）、QQ 群、关于、声明、退出登录。
- 通用：微信扫码登录（2 秒轮询，305=失效，429=限流）、viewer mutation（壁纸收藏/关注用户/帖子与壁纸状态批量查询）、无 WebView、无构建日期。

## 7. 建议的补齐顺序（仅供参考，不替用户决策）

1. **先补详情页真数据**（G12+G13+G14）：一个 `getWallpaperDetails` 调用补齐作者、推荐、标签、所属板块，全是匿名可调、已验证，改动最小、收益最大。
2. **再补社区的「读」**（G22+G23 部分 + G30+G29）：分享用户榜、热榜分数、帖子搜索、封顶提示；`repUser*` 形状实测后建模。
3. **再补「写」的第一批**（G1+G2+G3+G25）：发评论/回复、帖子点赞收藏、兑换码——接口形状已确认，只差登录实测。
4. **再补「写」的第二批**（G4+G5+G6+G7+G8+G9+G10+G11+G15）：发帖、上传、以图搜图、通知页、任务中心完整版、投稿管理、他人主页、换头像、打赏——每项都要登录实测，且发帖/上传/任务中心涉及多步流程。
5. **最后补联动与收尾**（G16+G17+G26+G27+G28+G33）：Altcha、次数用完弹窗、设置项、客服/公众号、协议页。
6. **不做**：G31/G32 桌面软件相关；签到/会员/轮播/活动横幅/专题页——网站上没有，不用补。
