import Foundation
import Security

/// A mail as the list shows it.
struct MailRow: Codable, Identifiable, Hashable {
    let id: Int
    /// Milliseconds since 1970
    let at: Double
    let sender: String
    let name: String
    let subject: String
    let start: String
    var seen: Bool

    var date: Date { Date(timeIntervalSince1970: at / 1000) }
    var from: String { name.isEmpty ? sender : name }
    var title: String { subject.isEmpty ? "No subject" : subject }
}

struct Mail: Codable {
    let id: Int
    let at: Double
    let sender: String
    let name: String
    let subject: String
    let text: String
    let html: String
    let files: [String]
    /// It couldn't be forwarded, so the files are only on the web page.
    let whole: Bool

    var date: Date { Date(timeIntervalSince1970: at / 1000) }
}

struct MailPage: Codable {
    let address: String
    let mails: [MailRow]
    let more: Bool
}

enum ServerError: LocalizedError {
    case notConnected, answered(String)
    var errorDescription: String? {
        switch self {
        case .notConnected: "This iPhone isn't connected any more. Connect it again."
        case .answered(let text): text
        }
    }
}

/// Talks to the mailbox at mail.highsaber.ing.
struct Server {
    static let site = URL(string: "https://mail.highsaber.ing")!
    static let scheme = "highsabermail"
    let key: String

    func list(before: Int? = nil, after: Int? = nil) async throws -> MailPage {
        var query: [URLQueryItem] = []
        if let before { query.append(.init(name: "before", value: String(before))) }
        if let after { query.append(.init(name: "after", value: String(after))) }
        return try await ask("mails", query: query)
    }
    func open(_ id: Int) async throws -> Mail { try await ask("mails/\(id)") }
    func delete(_ id: Int) async throws { let _: Nothing = try await ask("mails/\(id)", method: "DELETE") }
    func leave() async throws { let _: Nothing = try await ask("leave", method: "POST") }

    private struct Nothing: Codable {}
    private struct Problem: Codable { let error: String }

    private func ask<T: Decodable>(_ path: String, query: [URLQueryItem] = [], method: String = "GET") async throws -> T {
        var request = URLRequest(url: Self.site.appending(path: "api/" + path).appending(queryItems: query), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.httpMethod = method
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        let (data, answer) = try await URLSession.shared.data(for: request)
        let status = (answer as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 { throw ServerError.notConnected }
        guard status == 200 else { throw ServerError.answered((try? JSONDecoder().decode(Problem.self, from: data))?.error ?? "The mailbox answered with an error (\(status)).") }
        return try JSONDecoder().decode(T.self, from: data)
    }

    /// The key in the address that the web page opens after "Connect".
    static func key(in address: URL) -> String? {
        guard address.scheme == scheme, address.host() == "connected",
              let key = URLComponents(url: address, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "key" })?.value,
              key.wholeMatch(of: /[0-9a-f]{64}/) != nil else { return nil }
        return key
    }
}

/// Keeps the key in the keychain. It can be read in the background once the iPhone was unlocked after a restart, and never leaves it.
enum KeyStore {
    private static let what: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "mail.highsaber.ing", kSecAttrAccount: "key"]

    static func read() -> String? {
        var found: CFTypeRef?
        let status = SecItemCopyMatching(what.merging([kSecReturnData: true]) { $1 } as CFDictionary, &found)
        return status == errSecSuccess ? (found as? Data).flatMap { String(data: $0, encoding: .utf8) } : nil
    }

    @discardableResult static func save(_ key: String) -> Bool {
        remove()
        return SecItemAdd(what.merging([kSecValueData: Data(key.utf8), kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { $1 } as CFDictionary, nil) == errSecSuccess
    }

    static func remove() { SecItemDelete(what as CFDictionary) }
}
