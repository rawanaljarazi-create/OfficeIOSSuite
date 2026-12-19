import Foundation
import CryptoKit

enum CipherAlgorithm: String, CaseIterable, Identifiable {
    case aesGCM = "AES-256-GCM"
    case chaChaPoly = "ChaCha20-Poly1305"
    var id: String { rawValue }
}

enum CryptoEngine {
    static func deriveKey(passphrase: String, salt: Data) -> SymmetricKey {
        let inputKey = SymmetricKey(data: Data(passphrase.utf8))
        return HKDF<SHA256>.deriveKey(
            inputKeyMaterial: inputKey,
            salt: salt,
            info: Data("MachLab-v1-Envelope".utf8),
            outputByteCount: 32
        )
    }

    static func encrypt(plaintext: String, passphrase: String, algorithm: CipherAlgorithm) throws -> String {
        var saltBytes = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, saltBytes.count, &saltBytes)
        let salt = Data(saltBytes)
        let key = deriveKey(passphrase: passphrase, salt: salt)
        let data = Data(plaintext.utf8)

        let combined: Data
        let tag: String
        switch algorithm {
        case .aesGCM:
            let sealed = try AES.GCM.seal(data, using: key)
            guard let c = sealed.combined else { throw NSError(domain: "Crypto", code: 1) }
            combined = c
            tag = "AESGCM"
        case .chaChaPoly:
            let sealed = try ChaChaPoly.seal(data, using: key)
            combined = sealed.combined
            tag = "CHACHA"
        }

        var payload = Data()
        payload.append(salt)
        payload.append(combined)
        return "ML1:\(tag):\(payload.base64EncodedString())"
    }

    static func decrypt(envelope: String, passphrase: String) throws -> String {
        let parts = envelope.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ":")
        guard parts.count == 3, parts[0] == "ML1",
              let payload = Data(base64Encoded: String(parts[2])),
              payload.count > 28 else {
            throw NSError(domain: "Crypto", code: 2, userInfo: [NSLocalizedDescriptionKey: "Invalid ML1 envelope format"])
        }
        let salt = payload.prefix(16)
        let sealedData = payload.dropFirst(16)
        let key = deriveKey(passphrase: passphrase, salt: salt)

        let plain: Data
        switch parts[1] {
        case "AESGCM":
            let box = try AES.GCM.SealedBox(combined: sealedData)
            plain = try AES.GCM.open(box, using: key)
        case "CHACHA":
            let box = try ChaChaPoly.SealedBox(combined: sealedData)
            plain = try ChaChaPoly.open(box, using: key)
        default:
            throw NSError(domain: "Crypto", code: 3, userInfo: [NSLocalizedDescriptionKey: "Unknown cipher tag"])
        }
        return String(decoding: plain, as: UTF8.self)
    }

    static func generateCurve25519Pair() -> (pub: String, priv: String) {
        let priv = Curve25519.KeyAgreement.PrivateKey()
        return (
            priv.publicKey.rawRepresentation.base64EncodedString(),
            priv.rawRepresentation.base64EncodedString()
        )
    }

    static func sha256Hex(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func sha512Hex(_ text: String) -> String {
        SHA512.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func hmacSHA256Hex(message: String, key: String) -> String {
        let symKey = SymmetricKey(data: Data(key.utf8))
        let mac = HMAC<SHA256>.authenticationCode(for: Data(message.utf8), using: symKey)
        return mac.map { String(format: "%02x", $0) }.joined()
    }
}
