import Foundation
import Observation
import UserNotifications

/// What the app shows.
@MainActor @Observable
final class Mailbox {
    static let shared = Mailbox()

    private(set) var isConnected = false
    private(set) var address = ""
    private(set) var mails: [MailRow] = []
    private(set) var more = false
    private(set) var loaded = false
    var problem: String?
    var folder = Folder.inbox { didSet { if folder != oldValue { (mails, more, loaded, only) = ([], false, false, nil); Task { await refresh() } } } }
    /// Only mails of this kind are shown
    var only: Kind?
    /// What the iPhone's model says about each mail
    private(set) var judged = Judged.read()
    private var isJudging = false
    var shown: [MailRow] { only.map { kind in mails.filter { judged[$0.id]?.kind == kind } } ?? mails }
    /// The mail that is open
    var opened: [Int] = []

    private var server: Server? { KeyStore.read().map(Server.init) }
    #if DEBUG
    private let isSample = CommandLine.arguments.contains("-sample")
    #endif

    private init() {
        #if DEBUG
        if isSample { Sample.fill(self); return }
        #endif
        isConnected = KeyStore.read() != nil
    }

    #if DEBUG
    func show(address: String, mails: [MailRow], judged: [Int: Judgement] = [:]) { self.judged = judged; (self.address, self.mails, isConnected, loaded) = (address, mails, true, true) }
    #endif

    func connect(_ key: String) async {
        guard KeyStore.save(key) else { problem = "The key couldn't be saved on this iPhone."; return }
        Checker.told = nil
        (isConnected, problem) = (true, nil)
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        await refresh()
        Checker.schedule()
    }

    func disconnect() async {
        try? await server?.leave()
        forget()
        problem = nil
    }

    private func forget() {
        KeyStore.remove()
        Checker.told = nil
        Judged.forget()
        (judged, only, folder) = ([:], nil, .inbox)
        (isConnected, loaded, more, mails, opened, address) = (false, false, false, [], [], "")
    }

    func refresh() async {
        let asked = folder
        await work { page in
            // Another folder can have been opened meanwhile
            guard asked == self.folder else { return }
            (self.address, self.mails, self.more, self.loaded) = (page.address, page.mails, page.more, true)
            if asked == .inbox { Checker.remember(page.mails) }
        } with: { try await $0.list(asked) }
        await judgeNew()
    }

    func loadMore() async {
        guard more, let last = mails.last?.id else { return }
        let asked = folder
        await work { page in
            guard asked == self.folder else { return }
            self.mails += page.mails.filter { new in !self.mails.contains { $0.id == new.id } }
            self.more = page.more
        } with: { try await $0.list(asked, before: last) }
        await judgeNew()
    }

    func open(_ id: Int) async throws -> Mail {
        #if DEBUG
        if isSample { return Sample.mail(id) }
        #endif
        guard let server else { throw ServerError.notConnected }
        let mail = try await server.open(id)
        if let at = mails.firstIndex(where: { $0.id == id }) { mails[at].seen = true }
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["mail-\(id)"])
        return mail
    }

    /// Lets the iPhone's model read the mails of the inbox it doesn't know yet, one after the other, newest first.
    private func judgeNew() async {
        guard !isJudging, folder == .inbox, Judge.problem == nil, let server else { return }
        isJudging = true
        defer { isJudging = false }
        while folder == .inbox, let next = mails.first(where: { judged[$0.id] == nil && !failed.contains($0.id) })?.id {
            guard let mail = try? await server.look(at: next) else { return }
            guard let said = await Judge.judge(mail) else { failed.insert(next); continue }
            judged[next] = said
            Judged.keep(judged)
            // The mailbox has rules of its own, and decides from both
            guard let now = try? await server.judged(next, said) else { continue }
            if now.fine == true { clear(next) }
            if now.folder != Folder.inbox.rawValue, folder == .inbox { mails.removeAll { $0.id == next } }
        }
    }
    /// Takes the warning off a mail
    private func clear(_ id: Int) {
        judged[id] = judged[id]?.cleared
        Judged.keep(judged)
    }
    /// The model didn't want to say anything about these
    @ObservationIgnored private var failed: Set<Int> = []

    func start(_ answer: Draft.Answer, to id: Int) async throws -> Draft {
        guard let server else { throw ServerError.notConnected }
        let start = try await server.start(of: answer, to: id)
        return Draft(about: id, answer: answer, to: start.to, cc: start.cc, subject: start.subject, text: start.text)
    }

    func send(_ draft: Draft) async throws {
        guard let server else { throw ServerError.notConnected }
        try await server.send(draft)
        if folder == .sent { await refresh() }
    }

    func file(_ token: String) async throws -> Data {
        guard let server else { throw ServerError.notConnected }
        return try await server.file(token)
    }

    func move(_ id: Int, to folder: Folder) async {
        await work { _ in
            if folder == .inbox { self.clear(id) }
            self.mails.removeAll { $0.id == id }
            self.opened.removeAll { $0 == id }
        } with: { try await $0.move(id, to: folder) }
    }

    func delete(_ id: Int) async {
        await work { _ in
            self.mails.removeAll { $0.id == id }
            self.opened.removeAll { $0 == id }
        } with: { try await $0.delete(id) }
    }

    private func work<T>(_ done: (T) -> Void, with act: (Server) async throws -> T) async {
        #if DEBUG
        if isSample { return }
        #endif
        guard let server else { return }
        do {
            let answer = try await act(server)
            problem = nil
            done(answer)
        } catch is CancellationError {
        } catch let error as URLError where error.code == .cancelled {
        } catch {
            if case ServerError.notConnected = error { forget() }
            problem = error.localizedDescription
        }
    }
}
