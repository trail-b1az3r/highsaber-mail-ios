# HighSaber Mail

An iPhone app for the mailbox at mail.highsaber.ing: read, write, answer, forward and delete mails with pictures and files, and get a notification for new ones. iOS 17.4 or newer. Only the owner of HighSaber can connect it.

## Install with SideStore

1. On the iPhone, open this repository's Releases in Safari while signed in to GitHub, and download `HighSaberMail.ipa` from the newest one.
2. In SideStore, open My Apps, tap + and pick the file.
3. Open the app, tap Sign in with HighSaber, then Connect, and allow notifications.

With a free Apple account, SideStore has to refresh the app every 7 days, and only 3 apps can be installed at a time, SideStore included.

## Sorting with Apple Intelligence

On an iPhone with Apple Intelligence and iOS 26 or newer, the model built into iOS reads each new mail on the iPhone. It writes a one-line summary, sorts mails into kinds (the menu at the top right shows only one of them), and warns of scams. iOS takes the best model the iPhone has. Nothing of a mail goes to Apple or anybody else for it: the mailbox only hears the kind and the reason, adds them to its own rules, and moves scams and advertising out of the inbox. Those don't ring.

## Notifications

The app looks for new mail in the background. iOS decides when, often every few hours, and more often for apps that are opened a lot. Two things stop it: Background App Refresh turned off in Settings, and swiping the app away in the app switcher. Low Power Mode stops it too. New mail also shows up at once when the app is opened.

Instant notifications need Apple's push service, which asks for a paid Apple Developer account.

## Build

Each push to `main` runs the tests and makes a release. Started by hand under Actions, it also adds pictures of the app to the release. Started by hand for another branch, it runs the tests and keeps the pictures for a week, without a release. The mailbox itself is in `cloudflare/mail` of the HighSaber repository.
