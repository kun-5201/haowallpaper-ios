import CryptoKit
import SwiftUI

/// Altcha 人机验证（G16）：下载原图时站方返回 3004 就弹这个。
/// 流程：GET /pc/certify/challenge 拿 challenge/salt/maxnumber/signature，
/// 本地算 SHA-256 工作量证明（找一个 number，让 SHA256(salt + number)
/// 的十六进制以 challenge 开头），再 POST /pc/certify/verify，
/// 通过后调用方重试下载。
struct AltchaView: View {
    /// 验证通过后调用（调用方重试下载）。
    let onVerified: () -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var challenge: AltchaChallenge? = nil
    @State private var isLoadingChallenge = false
    @State private var isSolving = false
    @State private var solvedCount = 0
    @State private var totalCount = 0
    @State private var errorMessage: String? = nil
    @State private var solveTask: Task<Void, Never>? = nil

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("站方要求完成一次人机验证后才能继续下载。验证只在你的手机上算一道题，不上传任何个人信息，通过后自动重试下载。")
                    .font(.subheadline)
                    .foregroundColor(.secondary)

                if isLoadingChallenge {
                    HStack {
                        ProgressView()
                        Text("正在获取验证题目…")
                            .font(.subheadline)
                    }
                } else if let challenge {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("题目已就绪")
                            .font(.subheadline)
                        if isSolving {
                            ProgressView(value: Double(solvedCount), total: Double(max(totalCount, 1)))
                            Text("正在计算…已试 \(solvedCount) 次")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        } else {
                            Button("开始验证") {
                                solveTask = Task { await solve(challenge: challenge) }
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                } else if let errorMessage {
                    Text(errorMessage)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    Button("重试") {
                        Task { await loadChallenge() }
                    }
                    .buttonStyle(.bordered)
                }

                Spacer()
            }
            .padding()
            .navigationTitle("人机验证")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        solveTask?.cancel()
                        dismiss()
                    }
                }
            }
            .task {
                await loadChallenge()
            }
            .onDisappear {
                solveTask?.cancel()
            }
        }
    }

    private func loadChallenge() async {
        guard !isLoadingChallenge else { return }
        isLoadingChallenge = true
        errorMessage = nil
        defer { isLoadingChallenge = false }
        do {
            challenge = try await HaoAPI.fetchCertifyChallenge()
        } catch let error as APIError {
            errorMessage = error.errorDescription
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// 工作量证明：找 number ∈ [0, maxnumber)，使 SHA256("\(salt)\(number)")
    /// 的十六进制以 challenge 开头。每算 4096 个让出一次时间片，界面不卡。
    private func solve(challenge: AltchaChallenge) async {
        guard !isSolving else { return }
        isSolving = true
        errorMessage = nil
        solvedCount = 0
        totalCount = challenge.maxnumber
        defer { isSolving = false }
        var found: Int? = nil
        for number in 0..<challenge.maxnumber {
            if Task.isCancelled { return }
            let input = "\(challenge.salt)\(number)"
            let digest = SHA256.hash(data: Data(input.utf8))
            let hex = digest.map { String(format: "%02x", $0) }.joined()
            if hex.hasPrefix(challenge.challenge) {
                found = number
                break
            }
            if number % 4096 == 0 {
                solvedCount = number
                await Task.yield()
            }
        }
        guard let number = found else {
            if Task.isCancelled { return }
            errorMessage = "验证计算失败，请重试"
            return
        }
        do {
            let verified = try await HaoAPI.verifyCertify(number: number, challenge: challenge)
            if verified {
                dismiss()
                onVerified()
            } else {
                errorMessage = "验证未通过，请重试"
                await loadChallenge()
            }
        } catch let error as APIError {
            errorMessage = error.errorDescription
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
