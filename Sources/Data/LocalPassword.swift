import CommonCrypto
import CryptoKit
import Foundation

enum LocalPassword {
    static func record(_ password: String, existing: String? = nil) -> String? {
        let salt: [UInt8]
        if let existing, existing.hasPrefix("v2:") {
            let fields = existing.split(separator: ":")
            guard fields.count == 3, let bytes = Data(base64Encoded: String(fields[1])), bytes.count == 16 else { return nil }
            salt = Array(bytes)
        } else {
            if let existing {
                let legacy = SHA256.hash(data: Data(password.utf8)).map { String(format: "%02x", $0) }.joined()
                guard legacy == existing else { return nil }
            }
            salt = (0..<16).map { _ in UInt8.random(in: 0...255) }
        }
        var output = [UInt8](repeating: 0, count: 32)
        let status = password.withCString { bytes in
            CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), bytes, password.utf8.count,
                                  salt, salt.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                                  600_000, &output, 32)
        }
        guard status == kCCSuccess else { return nil }
        let record = "v2:\(Data(salt).base64EncodedString()):\(Data(output).base64EncodedString())"
        if let existing, existing.hasPrefix("v2:"), existing != record { return nil }
        return record
    }
}
