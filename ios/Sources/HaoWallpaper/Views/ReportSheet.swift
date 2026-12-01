import SwiftUI

/// 举报 sheet（G24，帖子评论 / 壁纸评论 / 帖子共用）：
/// 先调 getReportType 拿举报类型（已验证 7 个），拿不到就用已验证的列表兜底
///（违法违规 12、言语辱骂 13、色情低俗 2、血腥内容 3、恶意营销 4、侵犯权益 5、其他原因 6，
/// 这是站方实测返回的数据，不是编的）；选类型 + 可选补充说明，提交后提示。
struct ReportSheet: View {
    enum Target {
        case post(ptId: Int)
        case comment(source: Int, commentId: String)
    }

    let target: Target
    /// getReportType 的 type 参数：帖子 1、评论 2（站方 JS 的 reportMask type）。
    let reportType: Int

    @Environment(\.dismiss) private var dismiss

    @State private var types: [ReportType] = []
    @State private var selectedTypeId: Int? = nil
    @State private var content: String = ""
    @State private var isLoading = false
    @State private var isSubmitting = false
    @State private var message: String? = nil

    /// getReportType 拿不到时的兜底：站方实测返回的 7 个类型。
    private static let fallbackTypes: [(typeId: Int, tabName: String)] = [
        (12, "违法违规"), (13, "言语辱骂"), (2, "色情低俗"), (3, "血腥内容"),
        (4, "恶意营销"), (5, "侵犯权益"), (6, "其他原因"),
    ]

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                if isLoading {
                    HStack {
                        ProgressView()
                        Text("正在加载举报类型…")
                            .font(.subheadline)
                    }
                } else if types.isEmpty {
                    Text("举报类型暂不可用")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("举报原因")
                            .font(.subheadline)
                        ForEach(Array(types.enumerated()), id: \.offset) { _, type in
                            Button {
                                selectedTypeId = type.typeId
                            } label: {
                                HStack {
                                    Text(type.tabName ?? "其他")
                                        .font(.subheadline)
                                    Spacer()
                                    if selectedTypeId == type.typeId {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundColor(.accentColor)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            Divider()
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("补充说明（可选）")
                            .font(.subheadline)
                        TextField("写下具体情况，帮助审核更快处理", text: $content, axis: .vertical)
                            .textFieldStyle(.roundedBorder)
                            .lineLimit(3...6)
                    }
                }

                if let message {
                    Text(message)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }

                Spacer()

                Button {
                    Task { await submit() }
                } label: {
                    HStack {
                        if isSubmitting { ProgressView() }
                        Text("提交举报")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(isSubmitting || selectedTypeId == nil)
            }
            .padding()
            .navigationTitle("举报")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            .task {
                await loadTypes()
            }
        }
    }

    private func loadTypes() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let fetched = try await HaoAPI.fetchReportTypes(type: reportType)
            types = fetched.isEmpty ? Self.fallbackTypes.map { ReportType(tabName: $0.tabName, typeId: $0.typeId) } : fetched
        } catch {
            types = Self.fallbackTypes.map { ReportType(tabName: $0.tabName, typeId: $0.typeId) }
        }
    }

    private func submit() async {
        guard let typeId = selectedTypeId, !isSubmitting else { return }
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            switch target {
            case .post(let ptId):
                try await HaoAPI.reportPost(postsId: ptId, typeId: typeId, content: content)
            case .comment(let source, let commentId):
                try await HaoAPI.reportComment(source: source, commentId: commentId, typeId: typeId, content: content)
            }
            message = "举报已提交，感谢反馈"
            try? await Task.sleep(nanoseconds: 800_000_000)
            dismiss()
        } catch let error as APIError {
            message = error.errorDescription
        } catch {
            message = error.localizedDescription
        }
    }
}

// MARK: - ReportType 的手工构造（兜底列表用）

extension ReportType {
    init(tabName: String?, typeId: Int?) {
        self.tabName = tabName
        self.typeId = typeId
    }
}
