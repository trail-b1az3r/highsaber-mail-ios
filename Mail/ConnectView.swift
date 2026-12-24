import AuthenticationServices
import SwiftUI

struct ConnectView: View {
    @Environment(Mailbox.self) private var mailbox
    @Environment(\.webAuthenticationSession) private var web
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer()
            Image(systemName: "envelope.fill").font(.system(size: 56)).foregroundStyle(.tint).accessibilityHidden(true)
            Text("HighSaber Mail").font(.largeTitle.bold())
            Text("Sign in with the account that owns HighSaber. Then this iPhone can read your mails and tell you about new ones.").foregroundStyle(.secondary)
            if let problem = mailbox.problem { Text(problem).foregroundStyle(.red) }
            Spacer()
            Button(action: connect) { Text("Sign in with HighSaber").bold().frame(maxWidth: .infinity).foregroundStyle(.black) }
                .buttonStyle(.borderedProminent).controlSize(.large).disabled(busy)
        }
        .padding(24)
    }

    private func connect() {
        busy = true
        Task {
            defer { busy = false }
            do {
                let back = try await web.authenticate(using: Server.site.appending(path: "app"), callbackURLScheme: Server.scheme)
                guard let key = Server.key(in: back) else { mailbox.problem = "The answer didn't match this sign-in. Try again."; return }
                await mailbox.connect(key)
            } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            } catch { mailbox.problem = error.localizedDescription }
        }
    }
}
