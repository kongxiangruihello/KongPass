import LocalAuthentication
import CryptoKit
import VaultCore
import Security

enum Finger {
    static func query(_ salt: Data) -> [String:Any] {
        [kSecClass as String:kSecClassGenericPassword,
         kSecAttrService as String:"com.kongoffice.KongPass.unlock",
         kSecAttrAccount as String:salt.base64EncodedString(),
         kSecUseDataProtectionKeychain as String:true]
    }
    static func enroll(_ box: Box) throws {
        guard LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil),
              let acl = SecAccessControlCreateWithFlags(nil,kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
                .biometryCurrentSet,nil) else { throw Failure.invalid }
        var q = query(box.salt)
        q[kSecAttrAccessControl as String] = acl
        q[kSecValueData as String] = box.key.withUnsafeBytes { Data($0) }
        guard SecItemAdd(q as CFDictionary,nil) == errSecSuccess else { throw Failure.invalid }
    }
    static func remove(_ salt: Data) throws {
        let result = SecItemDelete(query(salt) as CFDictionary)
        guard result == errSecSuccess || result == errSecItemNotFound else { throw Failure.invalid }
    }
    static func unlock(_ salt: Data) throws -> Box {
        var q = query(salt)
        let context = LAContext()
        context.localizedReason = "解锁 KongPass 保险箱"
        q[kSecUseAuthenticationContext as String] = context
        q[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary,&result) == errSecSuccess,
              let data = result as? Data, data.count == 32 else { throw Failure.invalid }
        return Box(salt: salt, key: SymmetricKey(data: data))
    }
}
