import Foundation
import Security

/// macOS Keychain secret storage replacing Windows DPAPI ProtectedData files.
final class KeychainStore {
    let service: String

    init(service: String? = nil) {
        if let explicit = service, !explicit.isEmpty {
            self.service = explicit
        } else if let env = ProcessInfo.processInfo.environment["FOLIO_KEYCHAIN_SERVICE"], !env.isEmpty {
            self.service = env
        } else {
            self.service = Bundle.main.bundleIdentifier ?? "com.zhiyefolio.reader"
        }
    }

    private func account(for role: String) -> String {
        role == "translation" ? "translation" : "chat"
    }

    /// Checks key existence via attributes only so startup (`init`) never triggers a Keychain access prompt.
    func hasKey(role: String) -> Bool {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account(for: role),
            kSecReturnAttributes: kCFBooleanTrue as Any,
            kSecMatchLimit: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        return status == errSecSuccess
    }

    func loadKey(role: String) throws -> String {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account(for: role),
            kSecReturnData: kCFBooleanTrue as Any,
            kSecMatchLimit: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound {
            return ""
        }
        guard status == errSecSuccess, let data = item as? Data,
              let text = String(data: data, encoding: .utf8)
        else {
            throw FolioError("读取钥匙串中的 API 密钥失败（状态码 \(status)）。")
        }
        return text
    }

    @discardableResult
    func saveKey(role: String, rawValue: String) throws -> Bool {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let acct = account(for: role)
        let baseQuery: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: acct,
        ]

        if trimmed.isEmpty {
            let status = SecItemDelete(baseQuery as CFDictionary)
            if status != errSecSuccess && status != errSecItemNotFound {
                throw FolioError("清除钥匙串中的 API 密钥失败（状态码 \(status)）。")
            }
            return hasKey(role: role)
        }

        guard let data = trimmed.data(using: .utf8) else {
            throw FolioError("API 密钥编码失败。")
        }

        let updateAttrs: [CFString: Any] = [
            kSecValueData: data,
            kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        let updateStatus = SecItemUpdate(baseQuery as CFDictionary, updateAttrs as CFDictionary)
        if updateStatus == errSecItemNotFound {
            var addQuery = baseQuery
            addQuery[kSecValueData] = data
            addQuery[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            addQuery[kSecAttrLabel] = "知页 Folio API 密钥 (\(acct))"
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            if addStatus != errSecSuccess {
                throw FolioError("保存 API 密钥到钥匙串失败（状态码 \(addStatus)）。")
            }
        } else if updateStatus != errSecSuccess {
            throw FolioError("更新钥匙串中的 API 密钥失败（状态码 \(updateStatus)）。")
        }
        return hasKey(role: role)
    }
}
