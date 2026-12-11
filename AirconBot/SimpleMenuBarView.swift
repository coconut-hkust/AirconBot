import SwiftUI
import AppKit

/// The simple menu bar panel. Shows the current status and the automation
/// details on Liquid Glass cards, with only the automation switch to change.
/// Clicking the automation details opens the app to change them.
struct SimpleMenuBarView: View {
    @EnvironmentObject var engine: AutomationEngine
    @EnvironmentObject var settings: AppSettings
    @Environment(\.openWindow) private var openWindow

    private func openApp() {
        openFromMenuBar(openWindow, id: "main")
    }

    var body: some View {
        GlassGroup {
            VStack(alignment: .leading, spacing: 12) {
                header
                if engine.needsSignIn {
                    Button("Sign In to the Aircon Website") {
                        openFromMenuBar(openWindow, id: "signin")
                    }
                    .glassButton(prominent: true)
                    .frame(maxWidth: .infinity)
                }
                resetButton
                statusCard
                automationCard
                footer
            }
            .padding(14)
        }
        .frame(width: 320)
    }

    // MARK: Parts

    private var header: some View {
        HStack {
            Image(systemName: engine.menuBarSymbol)
                .font(.title3)
                .frame(width: 32, height: 32)
                .glassCard(cornerRadius: 16)
            Text("AirconBot").font(.headline)
            Spacer()
            Toggle("Automation", isOn: $settings.automationEnabled)
                .toggleStyle(.switch)
                .labelsHidden()
                .help(settings.automationEnabled ? "Automation is on" : "Automation is paused")
        }
    }

    private var resetButton: some View {
        Button {
            Task { await engine.resetAndRunNow() }
        } label: {
            Label("Reset and Run Now", systemImage: "arrow.clockwise")
                .frame(maxWidth: .infinity)
        }
        .glassButton()
        .disabled(engine.isBusy)
        .help("Restarts the automation timer and runs a check now")
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Current Status").font(.subheadline.weight(.semibold))
            TimelineView(.periodic(from: .now, by: 1)) { context in
                VStack(alignment: .leading, spacing: 2) {
                    Text(engine.nextCheckText(context.date))
                    Text("Last Checked \(engine.lastCheckText)")
                        .foregroundStyle(.secondary)
                }
                .font(.caption)
                .monospacedDigit()
            }
            Divider().opacity(0.4)
            if let s = engine.current {
                row("Aircon", s.modeName)
                row("Fan Speed", s.speed.map { "\($0)" } ?? "?")
                row("Lights", s.lighting == 1 ? "On" : (s.lighting == 0 ? "Off" : "?"))
                row("Set Temperature", s.setpoint.map { String(format: "%.1f°C", $0) } ?? "?")
                row("Room Temperature", s.temp.map { String(format: "%.1f°C", $0) } ?? "?")
            }
            row("Status", engine.statusText)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(cornerRadius: 16)
    }

    private var automationCard: some View {
        Button(action: openApp) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Automation").font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(settings.automationEnabled ? "On" : "Paused")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(settings.automationEnabled ? Color.green : Color.orange)
                }
                Divider().opacity(0.4)
                row("Hours", "\(HKTime.clock(settings.startMinutes)) to \(HKTime.clock(settings.endMinutes))")
                row("Keep the Aircon On", settings.airconTarget.label)
                row("Fan Rule", settings.fanRuleEnabled
                    ? "Speed \(settings.fanTarget), \(HKTime.clock(settings.fanRuleStart)) to \(HKTime.clock(settings.fanRuleEnd))"
                    : "Off")
                row("Lights", settings.lightsRule.label)
                row("Check Every", "\(settings.intervalMinutes) min")
                HStack(spacing: 4) {
                    Spacer()
                    Text("Change in AirconBot")
                    Image(systemName: "arrow.up.forward.app")
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .glassCard(cornerRadius: 16, interactive: true)
        .help("Open AirconBot to change the automation")
    }

    private var footer: some View {
        HStack {
            Button("Open AirconBot", action: openApp)
                .glassButton()
            Spacer()
            Button("Quit") { NSApp.terminate(nil) }
                .glassButton()
        }
    }

    private func row(_ name: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name).foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(value).multilineTextAlignment(.trailing)
        }
        .font(.caption)
    }
}

// MARK: Liquid Glass with a fallback for macOS 14 and 15

/// Groups glass shapes so they blend together on macOS 26 and later.
private struct GlassGroup<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: 12) { content }
        } else {
            content
        }
    }
}

private extension View {
    @ViewBuilder
    func glassCard(cornerRadius: CGFloat, interactive: Bool = false) -> some View {
        if #available(macOS 26.0, *) {
            self.glassEffect(interactive ? .regular.interactive() : .regular,
                             in: .rect(cornerRadius: cornerRadius))
        } else {
            self.background(.regularMaterial, in: RoundedRectangle(cornerRadius: cornerRadius))
        }
    }

    @ViewBuilder
    func glassButton(prominent: Bool = false) -> some View {
        if #available(macOS 26.0, *) {
            if prominent { self.buttonStyle(.glassProminent) } else { self.buttonStyle(.glass) }
        } else {
            if prominent { self.buttonStyle(.borderedProminent) } else { self.buttonStyle(.bordered) }
        }
    }
}
