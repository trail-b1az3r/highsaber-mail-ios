import BackgroundTasks
import Foundation
import UserNotifications

/// Looks for new mail while the app is closed, and tells about it. iOS decides when: it learns from how often the app is opened.
enum Checker {
    static let name = "ing.highsaber.mail.check"
    private static let toldKey = "told"

    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: name)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    /// The newest mail that was seen in the list or told about. Nil until the list was loaded once, so that old mails don't all ring.
    static var told: Int? {
        get { UserDefaults.standard.object(forKey: toldKey) as? Int }
        set { UserDefaults.standard.set(newValue, forKey: toldKey) }
    }

    static func remember(_ mails: [MailRow]) { told = max(told ?? 0, mails.map(\.id).max() ?? 0) }

    static func check() async {
        guard let key = KeyStore.read(), let last = told, let page = try? await Server(key: key).list(after: last), !page.mails.isEmpty else { return }
        // What is a scam or advertising doesn't ring. There is little time in the background, so only a few are read
        var quiet: Set<Int> = []
        if Judge.problem == nil {
            var known = Judged.read()
            for row in page.mails.prefix(3) where known[row.id] == nil {
                guard let mail = try? await Server(key: key).look(at: row.id), let said = await Judge.judge(mail) else { continue }
                let now = try? await Server(key: key).judged(row.id, said)
                known[row.id] = now?.fine == true ? said.cleared : said
                if let now, now.folder != Folder.inbox.rawValue { quiet.insert(row.id) }
            }
            Judged.keep(known)
        }
        for note in notes(for: page.mails.filter { !quiet.contains($0.id) }) {
            try? await UNUserNotificationCenter.current().add(note)
        }
        remember(page.mails)
    }

    /// One for each mail, oldest first. With many, one that counts them.
    static func notes(for mails: [MailRow]) -> [UNNotificationRequest] {
        if mails.isEmpty { return [] }
        guard mails.count <= 5 else {
            let content = UNMutableNotificationContent()
            content.title = "\(mails.count) new mails"
            content.body = Set(mails.map(\.from)).sorted().prefix(4).joined(separator: ", ")
            content.sound = .default
            return [UNNotificationRequest(identifier: "many-\(mails[0].id)", content: content, trigger: nil)]
        }
        return mails.filter { !$0.seen }.sorted { $0.id < $1.id }.map { mail in
            let content = UNMutableNotificationContent()
            content.title = mail.from
            content.subtitle = mail.title
            content.body = mail.start
            content.sound = .default
            content.userInfo = ["mail": mail.id]
            return UNNotificationRequest(identifier: "mail-\(mail.id)", content: content, trigger: nil)
        }
    }
}
