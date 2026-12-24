import SwiftUI
import WebKit

struct MailView: View {
    let id: Int
    @Environment(Mailbox.self) private var mailbox
    @State private var mail: Mail?
    @State private var problem: String?

    var body: some View {
        Group {
            if let mail { content(mail) }
            else if let problem { ContentUnavailableView("This mail couldn't be opened", systemImage: "exclamationmark.triangle", description: Text(problem)) }
            else { ProgressView() }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Delete", systemImage: "trash", role: .destructive) { Task { await mailbox.delete(id) } } }
        .task(id: id) {
            do { mail = try await mailbox.open(id) } catch is CancellationError {} catch { problem = error.localizedDescription }
        }
    }

    private func content(_ mail: Mail) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(mail.subject.isEmpty ? "No subject" : mail.subject).font(.title2.bold())
                Text(mail.name.isEmpty ? mail.sender : "\(mail.name) (\(mail.sender))").font(.subheadline).textSelection(.enabled)
                Text(mail.date, format: .dateTime).font(.subheadline).foregroundStyle(.secondary)
                if let problem = mailbox.problem { Text(problem).foregroundStyle(.red) }
                if !mail.files.isEmpty {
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
