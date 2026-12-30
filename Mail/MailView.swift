import SwiftUI
import WebKit

struct MailView: View {
    let id: Int
    @Environment(Mailbox.self) private var mailbox
    @State private var mail: Mail?
    @State private var problem: String?
    @State private var draft: Draft?
    @State private var showsDetails = false

    var body: some View {
        Group {
            if let mail { content(mail) }
            else if let problem { ContentUnavailableView("This mail couldn't be opened", systemImage: "exclamationmark.triangle", description: Text(problem)) }
            else { ProgressView() }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Delete", systemImage: "trash", role: .destructive) { Task { await mailbox.delete(id) } }
            Menu {
                if mail?.folder != Folder.sent.rawValue {
                    Button("Reply", systemImage: "arrowshape.turn.up.left") { answer(.reply) }
                    Button("Reply to all", systemImage: "arrowshape.turn.up.left.2") { answer(.all) }
                }
                Button("Forward", systemImage: "arrowshape.turn.up.right") { answer(.forward) }
                if let now = mail?.folder.flatMap(Folder.init), now != .sent {
                    Section {
                        ForEach([Folder.inbox, .spam, .scam].filter { $0 != now }) { to in
                            Button(to == .inbox ? "This is fine" : to == .spam ? "This is spam" : "This is a scam", systemImage: to.symbol) { Task { await mailbox.move(id, to: to) } }
                        }
                    }
                }
            } label: { Label("Answer or sort", systemImage: "ellipsis.circle") }.disabled(mail == nil)
        }
        .sheet(item: $draft) { WriteView(draft: $0) }
        .task(id: id) {
            do { mail = try await mailbox.open(id) } catch is CancellationError {} catch { problem = error.localizedDescription }
        }
    }

    private func answer(_ how: Draft.Answer) {
        Task { do { draft = try await mailbox.start(how, to: id) } catch { mailbox.problem = error.localizedDescription } }
    }

    /// Why the mail was sorted out, or what the iPhone's model warns of
    private func warnings(_ mail: Mail) -> [String] {
        let sorted = mail.folder == Folder.scam.rawValue || mail.folder == Folder.spam.rawValue ? mail.signs ?? [] : []
        if sorted.isEmpty, let said = mailbox.judged[mail.id], said.kind == .scam { return [said.why.isEmpty ? "This looks like a scam." : said.why] }
        return sorted
    }

    private func content(_ mail: Mail) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(mail.subject.isEmpty ? "No subject" : mail.subject).font(.title2.bold())
                Text(mail.name.isEmpty ? mail.sender : "\(mail.name) (\(mail.sender))").font(.subheadline).textSelection(.enabled)
                Text(mail.date, format: .dateTime).font(.subheadline).foregroundStyle(.secondary)
                if let problem = mailbox.problem { Text(problem).foregroundStyle(.red) }
                let warnings = warnings(mail)
                if !warnings.isEmpty {
                    DisclosureGroup(isExpanded: $showsDetails) {
                        ForEach(warnings, id: \.self) { Text($0).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 2) }
                    } label: { Label(mail.folder == Folder.spam.rawValue ? "Looks like spam" : "Looks like a scam. Don't open links or answer", systemImage: "exclamationmark.shield").font(.subheadline.bold()).foregroundStyle(.red).multilineTextAlignment(.leading) }
                }
                if let kept = mail.kept, !kept.isEmpty {
                    ScrollView(.horizontal) { HStack(spacing: 10) { ForEach(kept) { KeptFile(file: $0) } } }
                } else if !mail.files.isEmpty {
                    Label(mail.files.joined(separator: ", "), systemImage: "paperclip").font(.subheadline)
                    if mail.whole { Link("Open on the web page to get the files", destination: Server.site.appending(path: "mail/\(mail.id)")).font(.subheadline) }
                    else { Text("The files are in your other inbox.").font(.subheadline).foregroundStyle(.secondary) }
                }
            }
            .padding(.horizontal)
            if mail.html.isEmpty {
                ScrollView { Text(mail.text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal) }
            } else {
                Page(html: mail.html).ignoresSafeArea(edges: .bottom)
            }
        }
    }
}

/// A file of a mail: a small picture, or its name. It can be saved or passed on once it is loaded.
private struct KeptFile: View {
    let file: Mail.Kept
    @Environment(Mailbox.self) private var mailbox
    @State private var place: URL?
    @State private var picture: UIImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let place { ShareLink(item: place) { label } } else { Button { Task { await load() } } label: { label } }
        }
        .accessibilityLabel(place == nil ? "Load \(file.name)" : "Share \(file.name)")
        .task { if file.picture && file.size < 4_000_000 { await load() } }
    }

    @ViewBuilder private var label: some View {
        if let picture { Image(uiImage: picture).resizable().scaledToFill().frame(width: 84, height: 84).clipShape(.rect(cornerRadius: 8)) }
        else {
            Label(failed ? "\(file.name) couldn't be loaded" : "\(file.name), \(file.size.formatted(.byteCount(style: .file)))", systemImage: place == nil ? "arrow.down.circle" : "square.and.arrow.up")
                .font(.subheadline).lineLimit(1).frame(minHeight: 44)
        }
    }

    private func load() async {
        do {
            let data = try await mailbox.file(file.token)
            // Its name comes from outside, so it may not lead to another folder
            let folder = FileManager.default.temporaryDirectory.appending(path: file.token), name = file.name.replacing(/[\/\\:]/, with: "_")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let to = folder.appending(path: ["", ".", ".."].contains(name) ? "file" : name)
            try data.write(to: to)
            if file.picture { picture = UIImage(data: data)?.preparingThumbnail(of: CGSize(width: 252, height: 252)) ?? UIImage(data: data) }
            (place, failed) = (to, false)
        } catch is CancellationError {} catch { failed = true }
    }
}

/// Shows the HTML of a mail. No scripts, and no pictures from elsewhere that tell the sender it was opened.
struct Page: UIViewRepresentable {
    let html: String

    static func whole(_ html: String) -> String {
        """
        <!doctype html><meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; img-src data:">
        <meta name="viewport" content="width=device-width"><style>body { font: -apple-system-body; margin: 16px; overflow-wrap: anywhere } img { max-width: 100% }</style>
        """ + html
    }

    func makeCoordinator() -> Links { Links() }
    func makeUIView(context: Context) -> WKWebView {
        let settings = WKWebViewConfiguration()
        settings.websiteDataStore = .nonPersistent()
        settings.defaultWebpagePreferences.allowsContentJavaScript = false
        let view = WKWebView(frame: .zero, configuration: settings)
        view.navigationDelegate = context.coordinator
        view.loadHTMLString(Self.whole(html), baseURL: nil)
        return view
    }
    func updateUIView(_ view: WKWebView, context: Context) {}

    /// Tapped links open outside the app. Nothing else may leave the mail.
    final class Links: NSObject, WKNavigationDelegate {
        func webView(_ view: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard let address = action.request.url else { return .cancel }
            if address.absoluteString == "about:blank" { return .allow }
            if action.navigationType == .linkActivated, ["https", "http", "mailto"].contains(address.scheme?.lowercased()) { await UIApplication.shared.open(address) }
            return .cancel
        }
    }
}
