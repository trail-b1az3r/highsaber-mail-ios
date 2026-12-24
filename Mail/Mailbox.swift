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
    func show(address: String, mails: [MailRow]) { (self.address, self.mails, isConnected, loaded) = (address, mails, true, true) }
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
        (isConnected, loaded, more, mails, opened, address) = (false, false, false, [], [], "")
    }

    func refresh() async {
        await work { page in
            (self.address, self.mails, self.more, self.loaded) = (page.address, page.mails, page.more, true)
            Checker.remember(page.mails)
        } with: { try await $0.list() }
    }

    func loadMore() async {
        guard more, let last = mails.last?.id else { return }
        await work { page in
            self.mails += page.mails.filter { new in !self.mails.contains { $0.id == new.id } }
            self.more = page.more
        } with: { try await $0.list(before: last) }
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
