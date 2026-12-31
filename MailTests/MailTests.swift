import Foundation
import Testing
@testable import Mail

struct MailTests {
    private func row(_ id: Int, seen: Bool = false) -> MailRow { .init(id: id, at: 0, sender: "a@b.c", name: id == 1 ? "Ann" : "", subject: "", start: "x", seen: seen) }

    @Test func onlyTheRightAddressHasAKey() {
        let key = String(repeating: "a1", count: 32)
        #expect(Server.key(in: URL(string: "highsabermail://connected?key=\(key)")!) == key)
        for wrong in ["highsabermail://connected", "highsabermail://connected?key=short", "highsabermail://other?key=\(key)", "https://connected?key=\(key)"] { #expect(Server.key(in: URL(string: wrong)!) == nil) }
    }

    @Test func whatTheServerSendsIsRead() throws {
        let page = try JSONDecoder().decode(MailPage.self, from: Data(#"{"address":"a@b.c","mails":[{"id":2,"at":1700000000000,"sender":"x@y.z","name":"","subject":"","seen":false,"start":"","whole":true}],"more":false}"#.utf8))
        #expect(page.mails[0].from == "x@y.z")
        #expect(page.mails[0].title == "No subject")
        #expect(page.mails[0].date == Date(timeIntervalSince1970: 1_700_000_000))
        let mail = try JSONDecoder().decode(Mail.self, from: Data(#"{"id":2,"at":1,"sender":"x","name":"","subject":"","text":"t","html":"","files":["a.pdf"],"seen":true,"whole":false}"#.utf8))
        #expect(mail.files == ["a.pdf"])
    }

    @Test func eachNewMailIsToldOnceAndManyTogether() {
        let few = Checker.notes(for: [row(3), row(2, seen: true), row(1)])
        #expect(few.map(\.identifier) == ["mail-1", "mail-3"])
        #expect(few[0].content.title == "Ann")
        #expect(few[0].content.userInfo["mail"] as? Int == 1)
        let many = Checker.notes(for: (1...8).reversed().map { row($0) })
        #expect(many.map(\.content.title) == ["8 new mails"])
    }

    @Test func theModelsAnswerIsRead() {
        #expect(Judge.kind(in: "Scam.") == .scam)
        for odd in ["I can't help with that", "personal or scam", "", "This is a long answer that only happens to have the word scam in it"] { #expect(Judge.kind(in: odd) == nil) }
        #expect(Judgement(kind: .scam, summary: "", why: "", sure: true).points == (9, 0))
        #expect(Judgement(kind: .advertising, summary: "", why: "", sure: false).points == (0, 7))
        #expect(Judgement(kind: .account, summary: "", why: "", sure: true).points == (0, 0))
        #expect(Judge.plain("<head><style>b { x }</style></head><p>Hi&nbsp;you</p>\n<b>there</b>") == "Hi you there")
    }

    @Test func aMailThatIsFineLosesItsWarning() throws {
        let scam = Judgement(kind: .scam, summary: "Asks to confirm an address", why: "It has a link", sure: true)
        #expect(scam.cleared == Judgement(kind: .account, summary: "Asks to confirm an address", why: "", sure: false))
        let news = Judgement(kind: .newsletter, summary: "", why: "", sure: true)
        #expect(news.cleared == news)
        #expect(try JSONDecoder().decode(Verdict.self, from: Data(#"{"folder":"inbox","fine":true}"#.utf8)).fine == true)
        #expect(try JSONDecoder().decode(Verdict.self, from: Data(#"{"folder":"inbox"}"#.utf8)).fine == nil)
    }

    @Test func aDraftBecomesAForm() {
        var draft = Draft(about: 4, answer: .forward, to: "a@b.c", subject: "Fwd: é", text: "Hi")
        draft.files = [.init(name: "a\"\r\nX: y.png", type: "image/png", data: Data([1, 2]))]
        let form = String(decoding: draft.form(boundary: "x"), as: UTF8.self)
        #expect(form.hasPrefix("--x\r\nContent-Disposition: form-data; name=\"about\"\r\n\r\n4\r\n--x"))
        #expect(form.contains("name=\"subject\"\r\n\r\nFwd: é\r\n"))
        #expect(form.contains("filename=\"a___X: y.png\"\r\nContent-Type: image/png\r\n\r\n\u{1}\u{2}\r\n--x--"))
        #expect(form.contains("name=\"with\""))
    }

    @Test func aMailCanNotLoadAnything() { #expect(Page.whole("<b>x</b>").contains("default-src 'none'")) }
}
