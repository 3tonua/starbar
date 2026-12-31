import Foundation
import Security
import StarboardKit

enum KeychainStore {
    private static let service = "com.3tonua.starbar"
    private static let account = "app-store-connect"

    static func save(_ credentials: APICredentials) throws {
        let payload = StoredCredentials(credentials)
        let data = try JSONEncoder().encode(payload)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(add as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw StarboardError.unauthorized
        }
    }

    static func load() -> APICredentials? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(StoredCredentials.self, from: data).credentials
    }

    static func delete() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}

private struct StoredCredentials: Codable {
    var keyID: String
    var issuerID: String?
    var privateKeyPEM: String
    var vendorNumber: String?
    var isIndividual: Bool

    init(_ credentials: APICredentials) {
        keyID = credentials.keyID
        issuerID = credentials.issuerID
        privateKeyPEM = credentials.privateKeyPEM
        vendorNumber = credentials.vendorNumber
        isIndividual = credentials.isIndividual
    }

    var credentials: APICredentials {
        APICredentials(
            keyID: keyID,
            issuerID: issuerID,
            privateKeyPEM: privateKeyPEM,
            vendorNumber: vendorNumber,
            isIndividual: isIndividual
        )
    }
}

struct KeychainCredentials: CredentialProviding {
    func credentials() async throws -> APICredentials {
        guard let credentials = KeychainStore.load() else {
            throw StarboardError.disconnected
        }
        return credentials
    }
}
