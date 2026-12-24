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
        for note in notes(for: page.mails) {
            try? await UNUserNotificationCenter.current().add(note)
        }
        remember(page.mails)
    }

    /// One for each mail, oldest first. With many, one that counts them.
    static func notes(for mails: [MailRow]) -> [UNNotificationRequest] {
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
