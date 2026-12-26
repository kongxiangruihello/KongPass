import Foundation
import LocalAuthentication
import CryptoKit
import Security

public enum Finger {
    struct Record: Codable {
        let enclave: Data
        let peer: Data
        let wrapped: Data
    }
    public static func file(_ salt: Data, in folder: URL = VaultSlot.root) -> URL {
        let id = salt.map { String(format: "%02x", $0) }.joined()
        return folder.appendingPathComponent("touch-\(id).json")
    }
    public static func enabled(_ salt: Data, in folder: URL = VaultSlot.root) -> Bool {
        FileManager.default.fileExists(atPath: file(salt,in:folder).path)
    }
    public static var problem: String? {
        let context = LAContext()
        var error: NSError?
        guard SecureEnclave.isAvailable else { return "此 Mac 不支持安全隔区，请用主密码解锁。" }
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error),
              context.biometryType == .touchID else {
            return error?.localizedDescription ?? "请先在系统设置中添加 Touch ID 指纹。"
        }
        return nil
    }
    public static func context() -> LAContext {
        let c = LAContext()
        c.localizedReason = "使用 Touch ID 访问 KongPass 本机保险箱"
        c.localizedFallbackTitle = ""
        return c
    }
    public typealias DeviceKey = SecureEnclave.P256.KeyAgreement.PrivateKey
    public static func wrappingKey(_ key: DeviceKey, peer: Data, salt: Data) throws -> SymmetricKey {
        let pub = try P256.KeyAgreement.PublicKey(x963Representation: peer)
        let secret = try key.sharedSecretFromKeyAgreement(with: pub)
        return secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: salt,
            sharedInfo: Data("KongPass/TouchID/v1".utf8), outputByteCount: 32)
    }
    public static func make(_ box: Box) throws -> Data {
        guard problem == nil, let acl = SecAccessControlCreateWithFlags(nil,
            kSecAttrAccessibleWhenUnlockedThisDeviceOnly, [.privateKeyUsage,.biometryCurrentSet], nil)
            else { throw Failure.invalid }
        let auth = context()
        defer { auth.invalidate() }
        let key = try DeviceKey(compactRepresentable: false, accessControl: acl, authenticationContext: auth)
        let peer = P256.KeyAgreement.PrivateKey().publicKey.x963Representation
        let restored = try DeviceKey(dataRepresentation: key.dataRepresentation, authenticationContext: auth)
        let wrap = try wrappingKey(restored, peer: peer, salt: box.salt)
        guard let data = try AES.GCM.seal(box.key.withUnsafeBytes { Data($0) }, using: wrap,
            authenticating: box.salt).combined else { throw Failure.invalid }
        return try JSONEncoder().encode(Record(enclave:key.dataRepresentation,peer:peer,wrapped:data))
    }
    public static func unlock(_ salt: Data, in folder: URL = VaultSlot.root) throws -> Box {
        let r = try JSONDecoder().decode(Record.self, from: Attachment.boundedRead(file(salt,in:folder),limit:65536))
        let auth = context()
        defer { auth.invalidate() }
        let key = try DeviceKey(dataRepresentation:r.enclave,authenticationContext:auth)
        let wrap = try wrappingKey(key, peer:r.peer, salt:salt)
        let data = try AES.GCM.open(AES.GCM.SealedBox(combined:r.wrapped),using:wrap,authenticating:salt)
        guard data.count == 32 else { throw Failure.invalid }
        return Box(salt:salt,key:SymmetricKey(data:data))
    }
}
