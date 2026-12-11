import SwiftUI
import AppKit

// AirconBot keeps a prepaid HKUST hall room aircon cooling on a schedule
// through the hall aircon website (w5.ab.ust.hk), and lets you control the
// aircon by hand. It lives in the menu bar and keeps running when its
// window is closed.

@main
struct AirconBotApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var engine = AutomationEngine.shared

    var body: some Scene {
        Window("AirconBot", id: "main") {
            ContentView()
                .environmentObject(engine)
                .environmentObject(engine.settings)
                .frame(minWidth: 560, minHeight: 640)
        }
        .windowResizability(.contentMinSize)

        Window("Sign In to the Aircon Website", id: "signin") {
            SignInView()
                .environmentObject(engine)
        }
        .windowResizability(.contentMinSize)

        MenuBarExtra {
            MenuBarPanel()
                .environmentObject(engine)
                .environmentObject(engine.settings)
        } label: {
            Image(systemName: engine.menuBarSymbol)
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { @MainActor in
            AutomationEngine.shared.start()
        }
    }
}
