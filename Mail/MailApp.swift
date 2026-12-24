import SwiftUI
import UserNotifications

@main
struct MailApp: App {
    @UIApplicationDelegateAdaptor(Delegate.self) private var delegate
    @State private var mailbox = Mailbox.shared
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            Group {
                if mailbox.isConnected { MailList() } else { ConnectView() }
            }
            .environment(mailbox)
            .tint(.brand)
            .preferredColorScheme(.dark)
        }
        .onChange(of: phase) { _, now in
            if now == .active { Task { await mailbox.refresh() } }
            if now == .background { Checker.schedule() }
        }
        .backgroundTask(.appRefresh(Checker.name)) {
            // The next one first, in case this one runs out of time
            Checker.schedule()
            await Checker.check()
        }
    }
}

/// Opens the mail whose notification was tapped, and shows notifications while the app is open too.
final class Delegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let id = response.notification.request.content.userInfo["mail"] as? Int else { return }
        await MainActor.run { Mailbox.shared.opened = [id] }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .sound] }
}

extension Color {
    /// HighSaber's magenta
    static let brand = Color(red: 1, green: 61 / 255, blue: 242 / 255)
}
