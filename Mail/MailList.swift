import SwiftUI
import UserNotifications

struct MailList: View {
    @Environment(Mailbox.self) private var mailbox
    @Environment(\.scenePhase) private var phase
    @State private var asks = false
    @State private var silent = false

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
                ForEach(mailbox.mails) { mail in
                    NavigationLink(value: mail.id) { Row(mail: mail) }
                        .swipeActions { Button("Delete", role: .destructive) { Task { await mailbox.delete(mail.id) } } }
                }
                if mailbox.more {
                    ProgressView().frame(maxWidth: .infinity).id(mailbox.mails.last?.id).task { await mailbox.loadMore() }
                }
            }
            .listStyle(.plain)
            .overlay {
                if !mailbox.loaded && mailbox.problem == nil { ProgressView() }
                else if mailbox.loaded && mailbox.mails.isEmpty { ContentUnavailableView("No mails yet", systemImage: "envelope.open", description: Text("New ones show up here.")) }
            }
            .refreshable { await mailbox.refresh() }
            .navigationTitle("Mails")
            .navigationDestination(for: Int.self) { MailView(id: $0) }
            .toolbar {
                Menu {
                    Section(mailbox.address) { Button("Disconnect this iPhone", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) { asks = true } }
                } label: { Label("Mailbox", systemImage: "ellipsis.circle") }
            }
            .confirmationDialog("Disconnect this iPhone?", isPresented: $asks, titleVisibility: .visible) {
                Button("Disconnect", role: .destructive) { Task { await mailbox.disconnect() } }
            } message: { Text("Your mails stay in the mailbox. You can sign in again at any time.") }
            .task(id: phase) { silent = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied }
        }
    }
}

private struct Row: View {
    let mail: MailRow

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Circle().fill(mail.seen ? Color.clear : .accentColor).frame(width: 9, height: 9).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(mail.from).font(.headline).fontWeight(mail.seen ? .regular : .semibold).lineLimit(1)
                    Spacer()
                    Text(mail.date, format: Calendar.current.isDateInToday(mail.date) ? .dateTime.hour().minute() : .dateTime.day().month()).font(.subheadline).foregroundStyle(.secondary)
                }
                Text(mail.title).font(.subheadline).lineLimit(1)
                if !mail.start.isEmpty { Text(mail.start).font(.subheadline).foregroundStyle(.secondary).lineLimit(2) }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(mail.seen ? "" : "Unread")
    }
}
