import SwiftUI

@main
struct NXJCEApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene { Settings { EmptyView() } }
}
