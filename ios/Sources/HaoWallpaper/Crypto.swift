import Foundation
import CommonCrypto

/// haowallpaper.com 接口加解密（2026-11-30 实测验证的格式，直接照着写）。
///
/// AES-128-CBC + PKCS7，KEY / IV 按 UTF-8 解析。
/// 请求：明文 JSON 加密后取原始密文的 Base64（不是 OpenSSL 盐格式），
/// URL 编码后放进 GET 参数 data。
/// 响应：外层 data 字段同样是 Base64 密文，同一密钥 CBC 解密，
/// 解密后去掉尾部 \0 再解析 JSON。
/// 注意：不要在请求里加 __responseCodec 参数（不加时服务端返回 CBC 格式；
/// 加了会返回 hwa1. 的 AES-GCM+gzip 新格式，App 不做那套）。
enum HaoCrypto {
    /// 注意第 10 位是大写字母 O，不是数字 0。
    static let key = "68zhehao2O776519"
    static let iv = "aa176b7519e84710"

    /// 明文 JSON 字符串 -> Base64 密文。
    static func encryptBase64(plaintext: String) -> String? {
        guard let plainData = plaintext.data(using: .utf8),
              let keyData = key.data(using: .utf8),
              let ivData = iv.data(using: .utf8),
              let cipherData = crypt(data: plainData, key: keyData, iv: ivData, operation: CCOperation(kCCEncrypt))
        else { return nil }
        return cipherData.base64EncodedString()
    }

    /// Base64 密文 -> 明文 JSON 字符串（去掉尾部 \0）。
    static func decryptBase64(_ base64: String) -> String? {
        guard let cipherData = Data(base64Encoded: base64, options: .ignoreUnknownCharacters),
              let keyData = key.data(using: .utf8),
              let ivData = iv.data(using: .utf8),
              let plainData = crypt(data: cipherData, key: keyData, iv: ivData, operation: CCOperation(kCCDecrypt))
        else { return nil }
        var bytes = [UInt8](plainData)
        while bytes.last == 0 { bytes.removeLast() }
        return String(bytes: bytes, encoding: .utf8)
    }

    private static func crypt(data: Data, key: Data, iv: Data, operation: CCOperation) -> Data? {
        let bufferSize = data.count + kCCBlockSizeAES128
        var buffer = Data(count: bufferSize)
        var numBytes = 0
        let status = key.withUnsafeBytes { keyPtr in
            iv.withUnsafeBytes { ivPtr in
                data.withUnsafeBytes { dataPtr in
                    buffer.withUnsafeMutableBytes { bufferPtr in
                        CCCrypt(operation,
                                CCAlgorithm(kCCAlgorithmAES),
                                CCOptions(kCCOptionPKCS7Padding),
                                keyPtr.baseAddress, key.count,
                                ivPtr.baseAddress,
                                dataPtr.baseAddress, data.count,
                                bufferPtr.baseAddress, bufferSize,
                                &numBytes)
                    }
                }
            }
        }
        guard status == kCCSuccess else { return nil }
        buffer.count = numBytes
        return buffer
    }

    /// HMAC-SHA256（站方 x-hw-trace 签名用）。
    static func hmacSHA256(key: Data, message: Data) -> Data? {
        var mac = Data(count: Int(CC_SHA256_DIGEST_LENGTH))
        key.withUnsafeBytes { keyPtr in
            message.withUnsafeBytes { messagePtr in
                mac.withUnsafeMutableBytes { macPtr in
                    CCHmac(CCHmacAlgorithm(kCCHmacAlgSHA256),
                           keyPtr.baseAddress, key.count,
                           messagePtr.baseAddress, message.count,
                           macPtr.baseAddress)
                }
            }
        }
        return mac
    }

    /// Base64URL 编码（无填充，站方签名格式用）。
    static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// Base64URL 解码（自动补填充）。
    static func base64URLDecode(_ string: String) -> Data? {
        var base64 = string
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = base64.count % 4
        if remainder > 0 {
            base64 += String(repeating: "=", count: 4 - remainder)
        }
        return Data(base64Encoded: base64)
    }
}
