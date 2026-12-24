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

    @Test func aMailCanNotLoadAnything() { #expect(Page.whole("<b>x</b>").contains("default-src 'none'")) }
}
