import Foundation
import Security

/// Where a mail is. Drafts are only on the web page.
enum Folder: String, CaseIterable, Identifiable {
    case inbox, sent, spam, scam
    var id: String { rawValue }
    var name: String {
        switch self {
        case .inbox: "Inbox"
        case .sent: "Sent"
        case .spam: "Spam"
        case .scam: "Scams"
        }
    }
    var symbol: String {
        switch self {
        case .inbox: "tray"
        case .sent: "paperplane"
        case .spam: "xmark.bin"
        case .scam: "exclamationmark.shield"
        }
    }
}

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
    // Mailboxes from before sorting don't say these
    var folder: String?
    var signs: [String]?
    var kept: [Kept]?

    /// A file that the mailbox has
    struct Kept: Codable, Identifiable, Hashable {
        let token: String
        let name: String
        let type: String
        let size: Int
        let picture: Bool
        var id: String { token }
    }

    var date: Date { Date(timeIntervalSince1970: at / 1000) }
}

/// What the mailbox decides from its own rules and the model's word.
struct Verdict: Codable {
    let folder: String
    // Mailboxes from before don't say it
    var fine: Bool?
}

/// What stands in an answer before anything is written.
struct AnswerStart: Codable {
    let to: String
    let cc: String
    let subject: String
    let text: String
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

    func list(_ folder: Folder = .inbox, before: Int? = nil, after: Int? = nil) async throws -> MailPage {
        var query: [URLQueryItem] = [.init(name: "folder", value: folder.rawValue)]
        if let before { query.append(.init(name: "before", value: String(before))) }
        if let after { query.append(.init(name: "after", value: String(after))) }
        return try await ask("mails", query: query)
    }
    func open(_ id: Int) async throws -> Mail { try await ask("mails/\(id)") }
    /// The mail, without it counting as read
    func look(at id: Int) async throws -> Mail { try await ask("mails/\(id)", query: [.init(name: "look", value: "1")]) }
    func start(of answer: Draft.Answer, to id: Int) async throws -> AnswerStart { try await ask("mails/\(id)/answer", query: [.init(name: "kind", value: answer.rawValue)]) }
    func move(_ id: Int, to folder: Folder) async throws { let _: Nothing = try await ask("mails/\(id)/move", method: "POST", body: JSONEncoder().encode(["to": folder.rawValue])) }
    /// Tells the mailbox what the iPhone's model thinks. The answer is the folder the mail is in now, and whether nothing speaks against it.
    func judged(_ id: Int, _ said: Judgement) async throws -> Verdict {
        struct What: Encodable { let why: String, scam: Int, spam: Int }
        return try await ask("mails/\(id)/judge", method: "POST", body: JSONEncoder().encode(What(why: said.why, scam: said.points.scam, spam: said.points.spam)))
    }
    func send(_ draft: Draft) async throws {
        let boundary = "mail-" + UUID().uuidString
        let _: Nothing = try await ask("write", method: "POST", body: draft.form(boundary: boundary), type: "multipart/form-data; boundary=" + boundary, wait: 120)
    }
    func file(_ token: String) async throws -> Data { try await load("files/" + token, wait: 60) }
    func delete(_ id: Int) async throws { let _: Nothing = try await ask("mails/\(id)", method: "DELETE") }
    func leave() async throws { let _: Nothing = try await ask("leave", method: "POST") }

    private struct Nothing: Codable {}
    private struct Problem: Codable { let error: String }

    private func ask<T: Decodable>(_ path: String, query: [URLQueryItem] = [], method: String = "GET", body: Data? = nil, type: String = "application/json", wait: TimeInterval = 20) async throws -> T {
        try JSONDecoder().decode(T.self, from: await load(path, query: query, method: method, body: body, type: type, wait: wait))
    }

    private func load(_ path: String, query: [URLQueryItem] = [], method: String = "GET", body: Data? = nil, type: String = "", wait: TimeInterval) async throws -> Data {
        var request = URLRequest(url: Self.site.appending(path: "api/" + path).appending(queryItems: query), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: wait)
        request.httpMethod = method
        if let body {
            request.httpBody = body
            request.setValue(type, forHTTPHeaderField: "Content-Type")
        }
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        let (data, answer) = try await URLSession.shared.data(for: request)
        let status = (answer as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 { throw ServerError.notConnected }
        guard status == 200 else { throw ServerError.answered((try? JSONDecoder().decode(Problem.self, from: data))?.error ?? "The mailbox answered with an error (\(status)).") }
        return data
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
