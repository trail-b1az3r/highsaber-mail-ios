import SwiftUI
import UserNotifications

struct MailList: View {
    @Environment(Mailbox.self) private var mailbox
    @Environment(\.scenePhase) private var phase
    @State private var asks = false
    @State private var silent = false
    @State private var draft: Draft?

    var body: some View {
        @Bindable var mailbox = mailbox
        NavigationStack(path: $mailbox.opened) {
            List {
                if let problem = mailbox.problem { Text(problem).foregroundStyle(.red) }
                if silent {
                    Button("Notifications are off. Turn them on in Settings.") {
                        if let settings = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(settings) }
                    }
                }
                ForEach(mailbox.shown) { mail in
                    NavigationLink(value: mail.id) { Row(mail: mail, judged: mailbox.judged[mail.id]) }
                        .swipeActions { Button("Delete", role: .destructive) { Task { await mailbox.delete(mail.id) } } }
                }
                if mailbox.more {
                    ProgressView().frame(maxWidth: .infinity).id(mailbox.mails.last?.id).task { await mailbox.loadMore() }
                }
            }
            .listStyle(.plain)
            .overlay {
                if !mailbox.loaded && mailbox.problem == nil { ProgressView() }
                else if mailbox.loaded && mailbox.shown.isEmpty && !mailbox.more {
                    if let only = mailbox.only { ContentUnavailableView("No mails of this kind", systemImage: only.symbol, description: Text("Choose All kinds to see the others.")) }
                    else { ContentUnavailableView("No mails here", systemImage: mailbox.folder.symbol, description: Text(mailbox.folder == .inbox ? "New ones show up here." : "")) }
                }
            }
            .refreshable { await mailbox.refresh() }
            .navigationTitle(mailbox.only?.name ?? mailbox.folder.name)
            .navigationDestination(for: Int.self) { MailView(id: $0) }
            .toolbar {
                Button("New mail", systemImage: "square.and.pencil") { draft = Draft() }
                Menu {
                    Picker("Folder", selection: $mailbox.folder) { ForEach(Folder.allCases) { Label($0.name, systemImage: $0.symbol).tag($0) } }
                    if mailbox.folder == .inbox {
                        if let problem = Judge.problem { Section(problem) {} }
                        else {
                            Picker("Kind", selection: $mailbox.only) {
                                Label("All kinds", systemImage: "tray.full").tag(Kind?.none)
                                ForEach(Kind.allCases) { Label($0.name, systemImage: $0.symbol).tag(Kind?.some($0)) }
                            }
                        }
                    }
                    Section(mailbox.address) { Button("Disconnect this iPhone", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) { asks = true } }
                } label: { Label("Mailbox", systemImage: "ellipsis.circle") }
            }
            #if DEBUG
            .onAppear { if CommandLine.arguments.contains("-write") { draft = Draft(to: "player@example.com", subject: "Your map", text: "Hi!") } }
            #endif
            .sheet(item: $draft) { WriteView(draft: $0) }
            .confirmationDialog("Disconnect this iPhone?", isPresented: $asks, titleVisibility: .visible) {
                Button("Disconnect", role: .destructive) { Task { await mailbox.disconnect() } }
            } message: { Text("Your mails stay in the mailbox. You can sign in again at any time.") }
            .task(id: phase) { silent = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied }
        }
    }
}

private struct Row: View {
    let mail: MailRow
    let judged: Judgement?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Circle().fill(mail.seen ? Color.clear : .brand).frame(width: 9, height: 9).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(mail.from).font(.headline).fontWeight(mail.seen ? .regular : .semibold).lineLimit(1)
                    Spacer()
                    Text(mail.date, format: Calendar.current.isDateInToday(mail.date) ? .dateTime.hour().minute() : .dateTime.day().month()).font(.subheadline).foregroundStyle(.secondary)
                }
                Text(mail.title).font(.subheadline).lineLimit(1)
                if let judged, judged.kind == .scam { Label("Looks like a scam", systemImage: judged.kind.symbol).font(.subheadline.bold()).foregroundStyle(.red) }
                if let judged, !judged.summary.isEmpty { Text(judged.summary).font(.subheadline).foregroundStyle(.secondary).lineLimit(2) }
                else if !mail.start.isEmpty { Text(mail.start).font(.subheadline).foregroundStyle(.secondary).lineLimit(2) }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(mail.seen ? "" : "Unread")
    }
}
