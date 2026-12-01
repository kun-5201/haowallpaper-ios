import SwiftUI

/// 任务中心完整版（G8）：三 tab——活动列表 / 待领取 / 领取记录。
///
/// 字段按站方真实字段解析（v2.0 之前按错键解析，显示“暂不可用”）：
/// title / description / rewardAmount + rewardType / acceptanceStatus
///（0 未接取、1 已接取、2 可领取、3 已领取）。
/// 接取：POST /pc/userTask/acceptTask（加密裸数字 taskId）；
/// 领取：POST /pc/userTask/claim（加密裸数字 logId）。
/// 待领取列表与领取记录的响应形状未定，按原始 JSON 宽容解析，解析不到就显示空态，不编数据。
/// 没有自己的 NavigationStack，靠祖先（ProfileView）的栈。
struct TaskCenterView: View {
    @EnvironmentObject private var authStore: AuthStore

    @State private var selectedTab = 0
    @State private var tasks: [TaskItem] = []
    @State private var claims: [TaskClaim] = []
    @State private var history: [TaskHistoryItem] = []
    @State private var isLoading = false
    @State private var loadFailed = false
    @State private var didLoad = false

    @State private var actingTaskId: Int? = nil
    @State private var actingLogId: Int? = nil
    @State private var message: String? = nil

    private static let tabs = ["活动列表", "待领取", "领取记录"]

    var body: some View {
        VStack(spacing: 0) {
            Picker("任务中心", selection: $selectedTab) {
                ForEach(Array(Self.tabs.enumerated()), id: \.offset) { index, title in
                    Text(title).tag(index)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.vertical, 8)
            .onChange(of: selectedTab) { _ in
                Task { await loadTab() }
            }
            Divider()
            contentView
        }
        .navigationTitle("任务中心")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if !didLoad {
                didLoad = true
                await loadTab()
            }
        }
    }

    private var contentView: some View {
        Group {
            if !authStore.isLoggedIn {
                LoginRequiredView(message: "登录后查看任务中心")
            } else if isLoading, tasks.isEmpty, claims.isEmpty, history.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if loadFailed, tasks.isEmpty, claims.isEmpty, history.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "list.clipboard")
                        .font(.largeTitle)
                        .foregroundColor(.secondary)
                    Text("任务中心暂不可用")
                        .foregroundColor(.secondary)
                    Button("重试") {
                        Task { await loadTab() }
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if selectedTab == 0 {
                            tasksSection
                        } else if selectedTab == 1 {
                            claimsSection
                        } else {
                            historySection
                        }
                    }
                    .padding(.horizontal)
                }
                // iOS 26 悬浮 tab 栏会盖住底部内容，留出 88pt。
                .safeAreaInset(edge: .bottom) {
                    Color.clear.frame(height: 88)
                }
            }
        }
    }

    // MARK: - 三 tab

    private var tasksSection: some View {
        Group {
            if tasks.isEmpty {
                Text("暂无任务")
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 40)
            } else {
                ForEach(tasks) { task in
                    taskRow(task: task)
                    Divider()
                }
            }
            if let message {
                Text(message)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(.vertical, 8)
            }
        }
    }

    private func taskRow(task: TaskItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(task.title)
                    .font(.subheadline)
                Spacer()
                Text(task.rewardText)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            if !task.description.isEmpty {
                Text(task.description)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            HStack(spacing: 12) {
                if let periodLabel = task.periodLabel, !periodLabel.isEmpty {
                    Text(periodLabel)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                if let progress = task.progressText {
                    Text("进度 \(progress)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                if let days = task.rewardValidDays {
                    Text("奖励有效期 \(days) 天")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                taskActionButton(task: task)
            }
        }
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private func taskActionButton(task: TaskItem) -> some View {
        switch task.actionState {
        case .accept:
            Button {
                Task { await accept(task: task) }
            } label: {
                if actingTaskId == task.taskId { ProgressView() } else { Text("接取") }
            }
            .buttonStyle(.bordered)
            .disabled(actingTaskId != nil)
        case .inProgress:
            Text("进行中")
                .font(.caption)
                .foregroundColor(.secondary)
        case .claimable:
            Button {
                Task { await claim(logId: task.logId ?? task.taskId, taskId: task.taskId) }
            } label: {
                if actingLogId == (task.logId ?? task.taskId) { ProgressView() } else { Text("领取") }
            }
            .buttonStyle(.borderedProminent)
            .disabled(actingLogId != nil)
        case .claimed:
            Text("已领取")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

    private var claimsSection: some View {
        Group {
            if claims.isEmpty {
                Text("没有待领取的奖励")
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 40)
            } else {
                ForEach(claims, id: \.logId) { claim in
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(claim.title)
                                .font(.subheadline)
                            Text(claim.rewardText)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Button {
                            Task { await claim(logId: claim.logId, taskId: nil) }
                        } label: {
                            if actingLogId == claim.logId { ProgressView() } else { Text("领取") }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(actingLogId != nil)
                    }
                    .padding(.vertical, 10)
                    Divider()
                }
            }
            if let message {
                Text(message)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(.vertical, 8)
            }
        }
    }

    private var historySection: some View {
        Group {
            if history.isEmpty {
                Text("暂无领取记录")
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 40)
            } else {
                ForEach(history) { item in
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.title)
                                .font(.subheadline)
                            if let time = item.completedTime, !time.isEmpty {
                                Text(time)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        Spacer()
                        Text(item.rewardText)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .padding(.vertical, 10)
                    Divider()
                }
            }
        }
    }

    // MARK: - 加载 / 接取 / 领取

    private func loadTab() async {
        guard !isLoading else { return }
        isLoading = true
        loadFailed = false
        message = nil
        defer { isLoading = false }
        do {
            if selectedTab == 0 {
                let raw = try await HaoAPI.fetchTaskCenterRaw()
                if let array = RawJSON.array(raw) {
                    tasks = array.map(TaskItem.init(dict:))
                } else {
                    loadFailed = true
                }
            } else if selectedTab == 1 {
                let raw = try await HaoAPI.fetchPendingClaims()
                claims = (RawJSON.array(raw) ?? []).map(TaskClaim.init(dict:))
            } else {
                let raw = try await HaoAPI.fetchRewardHistory(page: 1)
                history = (RawJSON.array(raw) ?? []).map(TaskHistoryItem.init(dict:))
            }
        } catch {
            loadFailed = true
        }
    }

    private func accept(task: TaskItem) async {
        guard actingTaskId == nil else { return }
        actingTaskId = task.taskId
        message = nil
        defer { actingTaskId = nil }
        do {
            try await HaoAPI.acceptTask(taskId: task.taskId)
            message = "已接取"
            await loadTab()
        } catch let error as APIError {
            message = error.errorDescription
        } catch {
            message = error.localizedDescription
        }
    }

    private func claim(logId: Int, taskId: Int?) async {
        guard actingLogId == nil else { return }
        actingLogId = logId
        message = nil
        defer { actingLogId = nil }
        do {
            try await HaoAPI.claimTask(logId: logId)
            message = "领取成功"
            await loadTab()
        } catch let error as APIError {
            message = error.errorDescription
        } catch {
            message = error.localizedDescription
        }
    }
}
