import Foundation
import Photos
import UIKit

enum SaveError: LocalizedError {
    case notAuthorized
    case noURL
    case downloadFailed
    case invalidImage
    case saveFailed(Error)

    var errorDescription: String? {
        switch self {
        case .notAuthorized:
            return "没有相册写入权限，请在系统设置里允许本 App 添加照片"
        case .noURL:
            return "没有可保存的文件链接"
        case .downloadFailed:
            return "文件下载失败，请检查网络后重试"
        case .invalidImage:
            return "下载的图片损坏，无法保存"
        case .saveFailed(let error):
            return "保存失败：\(error.localizedDescription)"
        }
    }
}

/// 保存到相册：静态下 previewPath 图片，动态下 videoPath 视频。
enum PhotoSaver {
    private static func ensureAddOnlyAuthorization() async throws {
        let status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        switch status {
        case .authorized, .limited:
            return
        case .notDetermined:
            let newStatus = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard newStatus == .authorized || newStatus == .limited else {
                throw SaveError.notAuthorized
            }
        default:
            throw SaveError.notAuthorized
        }
    }

    static func saveImage(from url: URL) async throws {
        try await ensureAddOnlyAuthorization()
        let data: Data
        do {
            (data, _) = try await URLSession.shared.data(from: url)
        } catch {
            throw SaveError.downloadFailed
        }
        guard UIImage(data: data) != nil else { throw SaveError.invalidImage }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: .photo, data: data, options: nil)
            }
        } catch {
            throw SaveError.saveFailed(error)
        }
    }

    static func saveImageData(_ data: Data) async throws {
        try await ensureAddOnlyAuthorization()
        guard UIImage(data: data) != nil else { throw SaveError.invalidImage }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: .photo, data: data, options: nil)
            }
        } catch {
            throw SaveError.saveFailed(error)
        }
    }

    static func saveVideo(from url: URL) async throws {
        try await ensureAddOnlyAuthorization()
        let tempURL: URL
        do {
            let (downloadedURL, _) = try await URLSession.shared.download(from: url)
            let destination = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension("mp4")
            try FileManager.default.moveItem(at: downloadedURL, to: destination)
            tempURL = destination
        } catch let error as SaveError {
            throw error
        } catch {
            throw SaveError.downloadFailed
        }
        defer { try? FileManager.default.removeItem(at: tempURL) }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                _ = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: tempURL)
            }
        } catch {
            throw SaveError.saveFailed(error)
        }
    }
}
