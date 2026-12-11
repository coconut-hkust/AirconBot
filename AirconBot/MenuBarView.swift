import SwiftUI
import AppKit
import QuartzCore

/// Opens an app window from the menu bar panel and closes the panel,
/// so the two don't overlap.
@MainActor
func openFromMenuBar(_ openWindow: OpenWindowAction, id: String) {
    var panels = NSApp.windows.filter { $0.className.contains("MenuBarExtra") && $0.isVisible }
    if panels.isEmpty, let key = NSApp.keyWindow, key is NSPanel {
        // The panel is the window you just clicked in.
        panels = [key]
    }
    panels.forEach(fadeOutAndClose)
    openWindow(id: id)
    NSApp.activate(ignoringOtherApps: true)
}

/// Fades a window out, closes it, then makes it fully visible again
/// so it looks normal the next time it opens.
@MainActor
private func fadeOutAndClose(_ window: NSWindow) {
    NSAnimationContext.runAnimationGroup({ context in
        context.duration = 0.25
        context.timingFunction = CAMediaTimingFunction(name: .easeOut)
        window.animator().alphaValue = 0
    }, completionHandler: {
        Task { @MainActor in
            window.close()
            window.alphaValue = 1
        }
    })
}

/// Picks the full or simple menu bar panel, as set in Mac › Menu bar.
struct MenuBarPanel: View {
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        switch settings.menuBarStyle {
        case .full: MenuBarView()
        case .simple: SimpleMenuBarView()
        }
    }
}

/// The full panel that opens from the menu bar icon.
struct MenuBarView: View {
    @EnvironmentObject var engine: AutomationEngine
    @EnvironmentObject var settings: AppSettings
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("AirconBot").font(.headline)
            Text(engine.statusText)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            if let s = engine.current, let t = s.temp {
                Text(String(format: "Room %.1f°C", t)).font(.caption).foregroundStyle(.secondary)
            }

            if engine.needsSignIn {
                Button("Sign In to the Aircon Website") {
                    openFromMenuBar(openWindow, id: "signin")
                }
                .buttonStyle(.borderedProminent)
            }

            Divider()

            Toggle("Automation", isOn: $settings.automationEnabled)

            Button("Reset and Run Now") { Task { await engine.resetAndRunNow() } }
                .disabled(engine.isBusy)
                .help("Restarts the automation timer and runs a check now")

            HStack {
                Button("Cooling") { Task { await engine.manualSet(mode: 2) } }
                Button("Fan Only") { Task { await engine.manualSet(mode: 3) } }
                Button("Off") { Task { await engine.manualSet(mode: 1) } }
            }
            .disabled(engine.isBusy)

            HStack {
                Text("Fan")
                ForEach(1...3, id: \.self) { n in
                    Button("\(n)") { Task { await engine.manualSet(fan: n) } }
                }
            }
            .disabled(engine.isBusy)

            HStack {
                Text("Lights")
                Button("On") { Task { await engine.manualSet(lights: 1) } }
                Button("Off") { Task { await engine.manualSet(lights: 0) } }
            }
            .disabled(engine.isBusy)

            HStack {
                Text("Temp").fixedSize()
                Button("−0.5°C") { Task { await engine.manualSet(setpointStep: -0.5) } }
                Button("+0.5°C") { Task { await engine.manualSet(setpointStep: 0.5) } }
                if let set = engine.current?.setpoint {
                    Text(String(format: "%.1f°C", set))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            .disabled(engine.isBusy)

            Divider()

            HStack {
                Button("Open AirconBot") {
                    openFromMenuBar(openWindow, id: "main")
                }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
        }
        .padding(14)
        .frame(width: 300)
    }
}
