import SwiftUI
import AppKit

enum AppVersion {
    static var text: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (build \(build))"
    }
}

struct ContentView: View {
    @EnvironmentObject var engine: AutomationEngine
    @EnvironmentObject var settings: AppSettings
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Form {
            if engine.needsSignIn {
                Section {
                    HStack {
                        Image(systemName: "person.crop.circle.badge.exclamationmark")
                        Text("AirconBot is not signed in to the aircon website yet.")
                        Spacer()
                        Button("Sign In") {
                            openWindow(id: "signin")
                            NSApp.activate(ignoringOtherApps: true)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            }
            NowSection()
            AutomationSection()
            ManualSection()
            LoginSection()
            LogSection()
            CheckSection()
            MacSection()
        }
        .formStyle(.grouped)
        .background(NoInitialFocus())
    }
}

/// macOS puts the keyboard focus in the first field when a window opens,
/// which was the automation Start time. A stray key press could then change
/// it, so this clears that focus the first time the window becomes active.
/// Clicking a field still focuses it as usual.
private struct NoInitialFocus: NSViewRepresentable {
    final class Watcher: NSView {
        private var token: NSObjectProtocol?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let token { NotificationCenter.default.removeObserver(token) }
            token = nil
            guard let window else { return }
            clear(window)
            token = NotificationCenter.default.addObserver(
                forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main
            ) { [weak self] _ in
                guard let self, let window = self.window else { return }
                self.clear(window)
                if let token = self.token { NotificationCenter.default.removeObserver(token) }
                self.token = nil
            }
        }

        private func clear(_ window: NSWindow) {
            DispatchQueue.main.async {
                window.makeFirstResponder(nil)
            }
        }

        deinit {
            if let token { NotificationCenter.default.removeObserver(token) }
        }
    }

    func makeNSView(context: Context) -> Watcher { Watcher() }
    func updateNSView(_ nsView: Watcher, context: Context) {}
}

// MARK: Current status

struct NowSection: View {
    @EnvironmentObject var engine: AutomationEngine
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        Section("Current Status") {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                LabeledContent(engine.nextCheckText(context.date)) {
                    Text("Last Checked: \(engine.lastCheckText)")
                        .monospacedDigit()
                }
            }
            if let s = engine.current {
                LabeledContent("Aircon", value: s.modeName)
                LabeledContent("Fan Speed", value: s.speed.map { "\($0)" } ?? "?")
                LabeledContent("Lights", value: s.lighting == 1 ? "On" : (s.lighting == 0 ? "Off" : "?"))
                LabeledContent("Set Temperature", value: s.setpoint.map { String(format: "%.1f°C", $0) } ?? "?")
                LabeledContent("Room Temperature", value: s.temp.map { String(format: "%.1f°C", $0) } ?? "?")
            }
            LabeledContent("Status", value: engine.statusText)
            HStack {
                // Only reads the aircon. It never changes anything.
                Button("Check Now") { Task { await engine.readNow() } }
                    .disabled(engine.isBusy)
                    .help("Reads the aircon now without changing anything")
                if engine.isBusy { ProgressView().controlSize(.small) }
            }
        }
    }
}

// MARK: Check and fix

struct CheckSection: View {
    @EnvironmentObject var engine: AutomationEngine
    @EnvironmentObject var settings: AppSettings
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Section {
            if engine.checks.isEmpty {
                Text("Click Run Check to see whether everything is working.")
                    .foregroundStyle(.secondary)
            }
            ForEach(engine.checks) { item in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: item.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(item.ok ? Color.green : Color.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name)
                        Text(item.detail).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let action = item.action {
                        Button("Turn On") { Task { await engine.perform(action) } }
                            .disabled(engine.checking)
                    }
                }
            }
            HStack {
                Button("Run Check") { Task { await engine.runChecks() } }
                Button("Fix Problems") {
                    Task {
                        if await engine.fixProblems() {
                            openWindow(id: "signin")
                            NSApp.activate(ignoringOtherApps: true)
                        }
                    }
                }
                if engine.checking { ProgressView().controlSize(.small) }
                Spacer()
                Button("Restart AirconBot") { engine.restartApp() }
            }
            .disabled(engine.checking || engine.isBusy)
        } header: {
            Text("Check and Fix")
        } footer: {
            if settings.showDescriptions {
                Text("Fix Problems restarts the timer, gets a fresh login. If it can't sign in by itself, it opens the sign-in window. Turn On switches on a setting that is off. AirconBot also fixes itself after 3 failed checks in a row.")
            }
        }
    }
}

// MARK: Manual control

struct ManualSection: View {
    @EnvironmentObject var engine: AutomationEngine
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        Section {
            LabeledContent("Aircon") {
                HStack {
                    Button("Off") { Task { await engine.manualSet(mode: 1) } }
                    Button("Cooling") { Task { await engine.manualSet(mode: 2) } }
                    Button("Fan Only") { Task { await engine.manualSet(mode: 3) } }
                }
            }
            LabeledContent("Fan Speed") {
                HStack {
                    ForEach(1...3, id: \.self) { n in
                        Button("\(n)") { Task { await engine.manualSet(fan: n) } }
                    }
                }
            }
            LabeledContent("Lights") {
                HStack {
                    Button("On") { Task { await engine.manualSet(lights: 1) } }
                    Button("Off") { Task { await engine.manualSet(lights: 0) } }
                }
            }
            LabeledContent("Set Temperature") {
                HStack {
                    Button("−0.5°C") { Task { await engine.manualSet(setpointStep: -0.5) } }
                    Button("+0.5°C") { Task { await engine.manualSet(setpointStep: 0.5) } }
                }
            }
        } header: {
            Text("Control the Aircon Now")
        } footer: {
            if settings.showDescriptions && settings.automationEnabled && engine.inAutomationWindow {
                Text("Automation is running now and will undo changes that go against its rules at the next check. Pause automation to keep a change.")
            }
        }
        .disabled(engine.isBusy)
    }
}

// MARK: Automation

struct AutomationSection: View {
    @EnvironmentObject var engine: AutomationEngine
    @EnvironmentObject var settings: AppSettings

    private func time(_ keyPath: ReferenceWritableKeyPath<AppSettings, Int>) -> Binding<Date> {
        Binding(
            get: { HKTime.date(fromMinutes: settings[keyPath: keyPath]) },
            set: { settings[keyPath: keyPath] = HKTime.minutes(from: $0) }
        )
    }

    /// The check interval, kept between 1 and 60 minutes.
    private var interval: Binding<Int> {
        Binding(
            get: { settings.intervalMinutes },
            set: { settings.intervalMinutes = min(60, max(1, $0)) }
        )
    }

    var body: some View {
        Section {
            Toggle("Automation", isOn: $settings.automationEnabled)

            LabeledContent("Timer") {
                Button("Reset and Run Now") { Task { await engine.resetAndRunNow() } }
                    .disabled(engine.isBusy)
                    .help("Restarts the automation timer and runs a check now")
            }

            Toggle("24 Hours", isOn: $settings.allDay)
                .help("Runs the automation all day instead of between the start and end times")
            if !settings.allDay {
                DatePicker("Start", selection: time(\.startMinutes), displayedComponents: .hourAndMinute)
                    .environment(\.timeZone, HKTime.zone)
                DatePicker("End", selection: time(\.endMinutes), displayedComponents: .hourAndMinute)
                    .environment(\.timeZone, HKTime.zone)
            }

            Picker("Keep the Aircon On", selection: $settings.airconTarget) {
                ForEach(AirconTarget.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)

            Toggle("Set the Fan Speed", isOn: $settings.fanRuleEnabled)
            if settings.fanRuleEnabled {
                Picker("Fan Speed", selection: $settings.fanTarget) {
                    Text("1 (Low)").tag(1)
                    Text("2").tag(2)
                    Text("3 (High)").tag(3)
                }
                .pickerStyle(.segmented)
                Toggle("Same as Aircon", isOn: $settings.fanSameAsAircon)
                // With Same as Aircon on, these show the automation hours and can't be changed.
                // With 24 Hours on as well, the fan rule runs all day and has no times to show.
                if !(settings.fanSameAsAircon && settings.allDay) {
                    DatePicker("Fan Rule From",
                               selection: settings.fanSameAsAircon ? time(\.startMinutes) : time(\.fanStartMinutes),
                               displayedComponents: .hourAndMinute)
                        .environment(\.timeZone, HKTime.zone)
                        .disabled(settings.fanSameAsAircon)
                    DatePicker("Fan Rule Until",
                               selection: settings.fanSameAsAircon ? time(\.endMinutes) : time(\.fanEndMinutes),
                               displayedComponents: .hourAndMinute)
                        .environment(\.timeZone, HKTime.zone)
                        .disabled(settings.fanSameAsAircon)
                }
            }

            Picker("Lights", selection: $settings.lightsRule) {
                ForEach(LightsRule.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)

            LabeledContent("Check Every") {
                HStack(spacing: 6) {
                    TextField("Minutes", value: interval, format: .number)
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 56)
                        .labelsHidden()
                    Text("min")
                    Stepper("Check Every", value: interval, in: 1...60)
                        .labelsHidden()
                }
            }

            Toggle("Notify Me About Problems", isOn: Binding(
                get: { settings.notificationsEnabled },
                set: { on in
                    settings.notificationsEnabled = on
                    if on { Task { await engine.turnOnNotifications() } }
                }
            ))
        } header: {
            Text("Automation (Hong Kong Time)")
        } footer: {
            if settings.showDescriptions {
                Text("\(settings.allDay ? "All day" : "From \(settings.hoursText)"), AirconBot checks every \(settings.intervalMinutes) min and keeps the aircon on \(settings.airconTarget.label.lowercased()). It can turn the aircon on but never turns it off. Your Mac has to stay awake and online.")
            }
        }
    }
}

// MARK: Login

struct LoginSection: View {
    @EnvironmentObject var engine: AutomationEngine
    @EnvironmentObject var settings: AppSettings
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Section {
            LabeledContent("HKUST Login", value: engine.tokenState)
            HStack {
                Button(engine.needsSignIn ? "Sign In" : "Sign In Again") {
                    openWindow(id: "signin")
                    NSApp.activate(ignoringOtherApps: true)
                }
                Button("Refresh Login Status") { Task { await engine.refreshLoginNow() } }
                Spacer()
                Button("Sign Out") { Task { await engine.signOut() } }
            }
        } header: {
            Text("Login")
        } footer: {
            if settings.showDescriptions {
                Text("Sign in once with your HKUST account. You type your password on HKUST's own page, so AirconBot never sees or stores it. After that it signs in again by itself when the login runs out.")
            }
        }
        .disabled(engine.isBusy)
    }
}

// MARK: Mac

struct MacSection: View {
    @EnvironmentObject var engine: AutomationEngine
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        Section("Mac") {
            Toggle("Open AirconBot When I Log In", isOn: Binding(
                get: { engine.launchAtLogin },
                set: { engine.setLaunchAtLogin($0) }
            ))
            Picker(selection: $settings.menuBarStyle) {
                ForEach(MenuBarStyle.allCases) { Text($0.label).tag($0) }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Menu Bar Panel")
                    if settings.showDescriptions {
                        Text(settings.menuBarStyle == .full
                             ? "Status, automation switch and aircon controls"
                             : "Status, automation details and automation switch")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .pickerStyle(.segmented)
            Toggle("Show Descriptions", isOn: $settings.showDescriptions)
            SavedSettingsRow()
            Button("Show the AirconBot Folder") {
                NSWorkspace.shared.open(TokenProvider.folder)
            }
            LabeledContent("Version", value: AppVersion.text)
        }
    }
}

/// Load and Save for the four saved sets of settings.
struct SavedSettingsRow: View {
    @EnvironmentObject var engine: AutomationEngine
    @EnvironmentObject var settings: AppSettings
    @State private var slot: SettingsSlot = .standard
    @State private var confirmLoad = false
    @State private var confirmSave = false

    private static let dateFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = HKTime.zone
        f.dateFormat = "d MMM yyyy, HH:mm"
        return f
    }()

    private var slotState: String {
        guard let s = settings.savedSlots[slot] else { return "\(slot.label) is empty" }
        let when = "Saved \(Self.dateFormat.string(from: s.savedAt))"
        return settings.matches(slot) ? "\(when), in use now" : when
    }

    var body: some View {
        LabeledContent {
            HStack(spacing: 8) {
                Picker("Saved Settings", selection: $slot) {
                    ForEach(SettingsSlot.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
                Button("Load") { confirmLoad = true }
                    .disabled(settings.savedSlots[slot] == nil)
                Button("Save") { confirmSave = true }
            }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text("Saved Settings")
                Text(slotState)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if settings.showDescriptions {
                    Text("Keeps the automation, fan, lights, check, notification and log settings. The Automation switch and the Mac settings are not saved.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .confirmationDialog("Load \(slot.label)?", isPresented: $confirmLoad) {
            Button("Load \(slot.label)") {
                if settings.load(slot) {
                    engine.log("SETTINGS loaded \(slot.label), \(engine.rulesSummary)")
                }
            }
        } message: {
            Text("Your current settings are replaced by \(slot.label). Save them first if you want to keep them.")
        }
        .confirmationDialog("Save to \(slot.label)?", isPresented: $confirmSave) {
            Button("Save to \(slot.label)") {
                settings.save(to: slot)
                engine.log("SETTINGS saved to \(slot.label), \(engine.rulesSummary)")
            }
        } message: {
            Text(settings.savedSlots[slot] == nil
                 ? "Your current settings are saved as \(slot.label)."
                 : "What is saved in \(slot.label) is replaced by your current settings.")
        }
    }
}

// MARK: Log

struct LogSection: View {
    @EnvironmentObject var engine: AutomationEngine
    @EnvironmentObject var settings: AppSettings

    /// Days to keep the log, kept between 1 and 365.
    private var days: Binding<Int> {
        Binding(
            get: { settings.logKeepDays },
            set: { settings.logKeepDays = min(365, max(1, $0)) }
        )
    }

    var body: some View {
        Section {
            ScrollView {
                Text(engine.logLines.suffix(100).reversed().joined(separator: "\n"))
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 180)

            Toggle("Auto Delete Old Log Entries", isOn: $settings.logAutoDeleteEnabled)
            if settings.logAutoDeleteEnabled {
                LabeledContent("Keep the Log For") {
                    HStack(spacing: 6) {
                        TextField("Days", value: days, format: .number)
                            .textFieldStyle(.roundedBorder)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 56)
                            .labelsHidden()
                        Text(settings.logKeepDays == 1 ? "day" : "days")
                        Stepper("Keep the Log For", value: days, in: 1...365)
                            .labelsHidden()
                    }
                }
            }
        } header: {
            Text("Log")
        } footer: {
            if settings.showDescriptions {
                if settings.logAutoDeleteEnabled {
                    Text("Entries older than \(settings.logKeepDays) day\(settings.logKeepDays == 1 ? "" : "s") are deleted from aircon.log by themselves.")
                } else {
                    Text("The log keeps every entry.")
                }
            }
        }
    }
}
