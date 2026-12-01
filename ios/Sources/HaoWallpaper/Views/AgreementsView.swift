import SwiftUI

/// 协议与规范（G33）：原生排版，文本来自站方原站 JS（已核实）：
/// 用户协议（/commentView，生效 2023-10-20，最近修改 2025-9-12）、
/// 隐私政策（站方隐私政策文档，运营方西安哲风网络科技有限公司）、
/// 社区规范（/communityGuidelines 全文）、软件协议（桌面软件协议，注明仅适用于桌面软件）。
/// 安全保障：站方没有单独的「安全保障」页，这里按站方已核实的联系与投诉渠道做说明，不编条款。
struct AgreementsView: View {
    var body: some View {
        List {
            NavigationLink("用户协议") {
                LegalTextView(title: "用户协议", resourceName: "user-agreement")
            }
            NavigationLink("隐私政策") {
                LegalTextView(title: "隐私政策", resourceName: "software-privacy")
            }
            NavigationLink("社区规范") {
                LegalTextView(title: "社区规范", resourceName: "community-guidelines")
            }
            NavigationLink("软件协议（桌面软件）") {
                LegalTextView(title: "软件协议", resourceName: "software-agreement")
            }
            NavigationLink("安全保障") {
                SafetyView()
            }
        }
        .navigationTitle("协议与规范")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// 协议正文页：从 bundle 里读 Legal/*.txt，按 ## / ### 分节显示。
/// 读不到文件时显示提示，不编内容。
private struct LegalTextView: View {
    let title: String
    let resourceName: String

    @State private var text: String? = nil

    var body: some View {
        Group {
            if let text {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(Array(legalParagraphs(text).enumerated()), id: \.offset) { _, paragraph in
                            if paragraph.hasPrefix("## ") {
                                Text(paragraph.dropFirst(3))
                                    .font(.headline)
                                    .padding(.top, 8)
                            } else if paragraph.hasPrefix("### ") {
                                Text(paragraph.dropFirst(4))
                                    .font(.subheadline)
                                    .fontWeight(.semibold)
                                    .padding(.top, 4)
                            } else if paragraph.hasPrefix("· ") {
                                Text(paragraph)
                                    .font(.subheadline)
                            } else {
                                Text(paragraph)
                                    .font(.subheadline)
                            }
                        }
                    }
                    .padding()
                }
            } else {
                Text("协议文本暂不可用")
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            text = Bundle.main.url(forResource: resourceName, withExtension: "txt")
                .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        }
    }

    private func legalParagraphs(_ text: String) -> [String] {
        text.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }
}

/// 安全保障：站方没有单独的「安全保障」页，以下全部是站方已核实的事实，
/// 不是编的条款：侵权投诉邮箱、在线客服时间、举报入口、账号安全提示。
private struct SafetyView: View {
    var body: some View {
        List {
            Section("侵权投诉") {
                Text("认为站内某个内容侵犯了你的作品，请发邮件到 haowallpaper@163.com，并附上身份证明、权属证明及详细侵权情况证明，平台收到后会尽快移除被控侵权内容。")
                    .font(.subheadline)
                Button("复制投诉邮箱") {
                    UIPasteboard.general.string = "haowallpaper@163.com"
                }
            }

            Section("举报") {
                Text("看到不合适的内容（色情擦边、血腥暴力、政治敏感、违法违禁、广告引流、辱骂人身攻击、公开他人隐私），点「举报」告诉平台，审核后会处理并通知你。")
                    .font(.subheadline)
            }

            Section("客服") {
                Text("在线客服：微信公众号「哲风壁纸」，周一至周五 10:00–20:00，周六、周日及节假日 14:00–20:00。平台不设客服电话，也没有其它工单网站或 App。")
                    .font(.subheadline)
            }

            Section("账号安全") {
                Text("妥善保管账号信息，不要把授权码、登录二维码分享给他人；不要用脚本、爬虫批量下载壁纸，违规使用会被站方冻结授权、限制下载。")
                    .font(.subheadline)
            }
        }
        .navigationTitle("安全保障")
        .navigationBarTitleDisplayMode(.inline)
    }
}
