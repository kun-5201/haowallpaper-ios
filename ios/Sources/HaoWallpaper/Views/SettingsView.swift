import SwiftUI

/// 设置页（G26）：低功耗模式 / 标签页模式两个本地开关（存在 UserDefaults，
/// 只影响本 App 的显示行为）；隐私设置与登录设备管理站方没有提供接口，
/// 这里只做说明，不编假接口。
/// 客服与公众号入口放在 CustomerServiceView（同一文件下方）。
struct SettingsView: View {
    @AppStorage("hao.lowPowerMode") private var lowPowerMode = false
    @AppStorage("hao.tabPageMode") private var tabPageMode = false

    var body: some View {
        Form {
            Section("显示") {
                Toggle("低功耗模式", isOn: $lowPowerMode)
                Text("开启后动态壁纸预览不自动播放，列表图片用更低的清晰度加载。")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Toggle("标签页模式", isOn: $tabPageMode)
                Text("开启后首页筛选以标签页形式展示（分类 / 颜色 / 心情 / 版式）。")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Section("隐私") {
                Text("隐私设置（列表可见性等）站方没有提供接口，本 App 不额外收集信息；登录信息只保存在本机，退出登录即清除。")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Section("登录设备") {
                Text("站方没有提供登录设备管理接口；如需下线其他设备，请在原站退出登录后重新登录。")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Section {
                NavigationLink {
                    CustomerServiceView()
                } label: {
                    Text("客服与公众号")
                }
                NavigationLink {
                    AgreementsView()
                } label: {
                    Text("协议与规范")
                }
            }
        }
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// 客服 / 微信公众号（G27）：站方 JS 里核实的真实信息。
/// 在线客服：微信公众号「哲风壁纸」，周一至周五 10:00–20:00，
/// 周六、周日及节假日 14:00–20:00；邮箱 haowallpaper@163.com（侵权投诉、个人信息相关请求）；
/// 商务合作官方微信号 zfwallpaper；平台不设客服电话，也没有其它工单网站或 App。
/// 官方 QQ 群号见用户协议文末（867144405）。
struct CustomerServiceView: View {
    @State private var copiedText: String? = nil

    var body: some View {
        List {
            Section("在线客服") {
                LabeledContent("微信公众号", value: "哲风壁纸")
                LabeledContent("在线时间", value: "周一至周五 10:00–20:00")
                Text("周六、周日及节假日 14:00–20:00")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                Button("复制公众号名称") {
                    UIPasteboard.general.string = "哲风壁纸"
                    copiedText = "已复制公众号名称「哲风壁纸」，微信搜索关注即可"
                }
            }

            Section("邮箱") {
                LabeledContent("邮箱", value: "haowallpaper@163.com")
                Text("侵权投诉、个人信息相关请求请发邮件。")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Button("复制邮箱") {
                    UIPasteboard.general.string = "haowallpaper@163.com"
                    copiedText = "已复制邮箱 haowallpaper@163.com"
                }
            }

            Section("商务合作") {
                LabeledContent("官方微信号", value: "zfwallpaper")
                Button("复制微信号") {
                    UIPasteboard.general.string = "zfwallpaper"
                    copiedText = "已复制微信号 zfwallpaper"
                }
            }

            Section("官方 QQ 群") {
                LabeledContent("群号", value: "867144405")
                Button("复制群号") {
                    UIPasteboard.general.string = "867144405"
                    copiedText = "已复制群号 867144405"
                }
            }

            Section {
                Text("平台不设客服电话，也没有其它工单网站或 App，请认准以上渠道。")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            if let copiedText {
                Section {
                    Text(copiedText)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
            }
        }
        .navigationTitle("客服与公众号")
        .navigationBarTitleDisplayMode(.inline)
    }
}
