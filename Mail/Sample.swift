#if DEBUG
import Foundation

/// Made-up mails for screenshots. Start the app with -sample.
@MainActor enum Sample {
    static func fill(_ mailbox: Mailbox) {
        let now = Date().timeIntervalSince1970 * 1000
        func row(_ id: Int, _ minutes: Double, _ name: String, _ subject: String, _ start: String, _ seen: Bool) -> MailRow { .init(id: id, at: now - minutes * 60_000, sender: "player@example.com", name: name, subject: subject, start: start, seen: seen) }
        mailbox.show(address: "you@example.com", mails: [
            row(3, 4, "Test Player", "How do I get my map ranked?", "Hi! I finished a map last week and would like to know what comes next.", false),
            row(2, 90, "A mapper with quite a long name", "A map pack with a long subject that has to be cut somewhere", "Here are the five maps we talked about.", false),
            row(1, 3000, "", "", "", true)
        ], judged: [3: .init(kind: .personal, summary: "A mapper asks how to get their map ranked.", why: "", sure: true)])
        if CommandLine.arguments.contains("-open") { mailbox.opened = [2] }
    }
    static func mail(_ id: Int) -> Mail {
        .init(id: id, at: Date().timeIntervalSince1970 * 1000, sender: "player@example.com", name: "A mapper", subject: "A map pack with a long subject that has to be cut somewhere", text: "Hello",
              html: "<h2>Hello</h2><p>Here are the five maps, see <a href=\"https://example.com\">this page</a>.</p><img src=\"https://example.com/track.png\" alt=\"A picture from elsewhere\"><script>document.body.innerHTML = 'scripts ran'</script>", files: ["maps.zip"], whole: true, folder: "inbox")
    }
}
#endif
