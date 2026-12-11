import Foundation
import SwiftUI
import Combine
import UserNotifications
import ServiceManagement
import WebKit
import AppKit

/// Runs the automation on a timer, does manual changes, and keeps a
/// status file and a log in ~/AirconBot.
@MainActor
final class AutomationEngine: ObservableObject {
    static let shared = AutomationEngine()

    let settings = AppSettings()

    @Published var current: FCUSettings?
    @Published var lastCheck: Date?
    @Published var statusText = "Not checked yet"
    @Published var tokenState = "Not checked yet"
    @Published var isBusy = false
    @Published var logLines: [String] = []
    @Published var launchAtLogin = false
    /// When the automation timer fires next.
    @Published var nextCheck: Date?

    private var timer: Timer?
    private var activity: NSObjectProtocol?
    private var cancellables = Set<AnyCancellable>()
    private var started = false

    private var logFile: URL { TokenProvider.folder.appendingPathComponent("aircon.log") }
    private var statusFile: URL { TokenProvider.folder.appendingPathComponent("status") }

    var menuBarSymbol: String {
        switch current?.mode {
        case 2: return "snowflake"
        case 3: return "fan"
        default: return "power"
        }
    }

    // MARK: Start and timer

    func start() {
        guard !started else { return }
        started = true
        // Keep the timer on time while the app is in the background.
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep],
                                                         reason: "AirconBot automation")
        try? FileManager.default.createDirectory(at: TokenProvider.folder, withIntermediateDirectories: true)
        loadLog()
        pruneLog(force: true)
        launchAtLogin = (SMAppService.mainApp.status == .enabled)
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }

        settings.$intervalMinutes
            .dropFirst()
            .receive(on: RunLoop.main)
            .debounce(for: .seconds(2), scheduler: RunLoop.main)
            .sink { [weak self] minutes in
                Task { @MainActor in
                    self?.reschedule()
                    self?.log("INTERVAL changed, now checking every \(minutes) min, timer restarted")
                }
            }
            .store(in: &cancellables)

        // Log changes to the automation hours once the picker settles.
        settings.$startMinutes.combineLatest(settings.$endMinutes)
            .dropFirst()
            .debounce(for: .seconds(2), scheduler: RunLoop.main)
            .sink { [weak self] start, end in
                Task { @MainActor in
                    self?.log("HOURS changed to \(HKTime.clock(start)) to \(HKTime.clock(end))")
                    self?.watchWindow()
                }
            }
            .store(in: &cancellables)

        // When automation is switched on, the first check comes 30 seconds
        // later instead of a whole interval later.
        settings.$automationEnabled
            .dropFirst()
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] on in
                Task { @MainActor in
                    guard let self else { return }
                    // Reset and Run Now just switched it on and set its own timer.
                    if let r = self.lastManualReset, Date().timeIntervalSince(r) < 2 { return }
                    if on {
                        self.reschedule(firstDelay: Self.startDelay)
                        self.logNextResult = true
                        let first = self.inAutomationWindow
                            ? "first check at \(self.nextCheckClock)"
                            : "outside the hours, waiting for \(HKTime.clock(self.settings.startMinutes))"
                        self.log("AUTOMATION_ON switched on, \(self.rulesSummary), \(first)")
                    } else {
                        self.log("AUTOMATION_PAUSED switched off, no more automatic checks until it is switched on")
                    }
                }
            }
            .store(in: &cancellables)

        // Clean the log right away when auto delete or the days change.
        settings.$logAutoDeleteEnabled.map { _ in () }
            .merge(with: settings.$logKeepDays.map { _ in () })
            .dropFirst(2)
            .debounce(for: .seconds(1), scheduler: RunLoop.main)
            .sink { [weak self] in
                Task { @MainActor in self?.pruneLog(force: true) }
            }
            .store(in: &cancellables)

        reschedule()
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        log("APP_STARTED version \(version), automation \(settings.automationEnabled ? "on, \(rulesSummary)" : "paused")")
        if settings.automationEnabled && inAutomationWindow {
            log("AUTOMATION_RUNNING inside the automation hours, checking now")
        }
        logNextResult = true
        wasInWindow = inAutomationWindow
        let watcher = Timer(timeInterval: 20, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.watchWindow() }
        }
        watcher.tolerance = 5
        RunLoop.main.add(watcher, forMode: .common)
        windowTimer = watcher
        Task { await self.checkNow() }
    }

    // MARK: Log details

    private var windowTimer: Timer?
    /// Whether it was inside the automation hours at the last look, to log
    /// when the hours begin and end.
    private var wasInWindow: Bool?
    /// Log the result of the next check even when nothing needed changing,
    /// so the log shows the first check after automation starts.
    private var logNextResult = false

    /// "hours 18:00 to 07:00, keep cooling, fan 3 from 18:00 to 07:00, lights leave as is, every 5 min"
    var rulesSummary: String {
        let fan = settings.fanRuleEnabled
            ? "fan \(settings.fanTarget) from \(HKTime.clock(settings.fanRuleStart)) to \(HKTime.clock(settings.fanRuleEnd))"
            : "fan rule off"
        return "hours \(HKTime.clock(settings.startMinutes)) to \(HKTime.clock(settings.endMinutes)), "
            + "keep \(settings.airconTarget.label.lowercased()), \(fan), "
            + "lights \(settings.lightsRule.label.lowercased()), every \(settings.intervalMinutes) min"
    }

    /// The next timer check as HH:mm:ss, Hong Kong time.
    var nextCheckClock: String {
        nextCheck.map { Self.clockFormat.string(from: $0) } ?? "unknown"
    }

    /// Logs when the automation hours begin and end.
    private func watchWindow() {
        let inside = inAutomationWindow
        defer { wasInWindow = inside }
        guard let was = wasInWindow, was != inside else { return }
        if inside {
            if settings.automationEnabled {
                logNextResult = true
                log("HOURS_STARTED automation hours began at \(HKTime.clock(settings.startMinutes)), \(rulesSummary), next check at \(nextCheckClock)")
            } else {
                log("HOURS_STARTED automation hours began at \(HKTime.clock(settings.startMinutes)) but automation is paused")
            }
        } else {
            let state = current.map { describe($0) } ?? "aircon state unknown"
            log("HOURS_ENDED automation hours ended at \(HKTime.clock(settings.endMinutes)), aircon left as is (\(state)), next start at \(HKTime.clock(settings.startMinutes))")
        }
    }

    /// How long after automation is switched on the first check runs.
    static let startDelay: TimeInterval = 30
    /// When Reset and Run Now was last used, so switching automation on
    /// from there doesn't also queue the 30 second first check.
    private var lastManualReset: Date?

    /// Restarts the timer. The first check comes after `firstDelay` seconds,
    /// or after one whole interval when it is nil; then every interval.
    func reschedule(firstDelay: TimeInterval? = nil) {
        timer?.invalidate()
        let seconds = TimeInterval(max(1, settings.intervalMinutes) * 60)
        let t = Timer(fire: Date().addingTimeInterval(firstDelay ?? seconds),
                      interval: seconds, repeats: true) { [weak self] _ in
            // Inside this callback the timer still reports the time it just
            // fired at, so work out the next check from the interval.
            let next = Date().addingTimeInterval(seconds)
            Task { @MainActor in
                self?.nextCheck = next
                await self?.tick()
            }
        }
        t.tolerance = 1
        RunLoop.main.add(t, forMode: .common)
        timer = t
        nextCheck = t.fireDate
    }

    var inAutomationWindow: Bool {
        HKTime.inWindow(HKTime.minutes(), start: settings.startMinutes, end: settings.endMinutes)
    }

    private static let clockFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = HKTime.zone
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    var lastCheckText: String {
        lastCheck.map { Self.clockFormat.string(from: $0) } ?? "never"
    }

    /// "Next check in 4 min 12 sec" and similar, for the status rows.
    func nextCheckText(_ now: Date) -> String {
        if isBusy { return "Checking now…" }
        if !settings.automationEnabled { return "Automation is paused" }
        if !inAutomationWindow { return "Automation starts at \(HKTime.clock(settings.startMinutes))" }
        guard let next = nextCheck else { return "Next check soon" }
        let left = max(0, Int(next.timeIntervalSince(now).rounded(.up)))
        if left < 60 { return "Next check in \(left) second\(left == 1 ? "" : "s")" }
        return "Next check in \(left / 60) min \(left % 60) sec"
    }

    /// One timer tick. Does nothing outside the automation hours or when paused.
    func tick() async {
        guard settings.automationEnabled, inAutomationWindow else { return }
        await runAutomation()
    }

    /// Reset and Run Now: switches automation on if it is paused, restarts
    /// the timer from now and runs a check straight away.
    func resetAndRunNow() async {
        lastManualReset = Date()
        if !settings.automationEnabled { settings.automationEnabled = true }
        reschedule()
        logNextResult = true
        log("AUTOMATION_RESET by hand, timer restarted, checking now, then every \(settings.intervalMinutes) min (next at \(nextCheckClock))")
        if !inAutomationWindow {
            log("AUTOMATION_RESET outside the automation hours, only reading the aircon until \(HKTime.clock(settings.startMinutes))")
        }
        await checkNow()
    }

    /// The "Check Now" button. Only reads the aircon and shows what it is
    /// doing. It never changes anything, even during the automation hours.
    func readNow() async {
        await refresh()
        if let s = current, lastCheck.map({ Date().timeIntervalSince($0) < 5 }) == true {
            log("CHECKED by hand, nothing changed, \(describe(s))")
        }
    }

    /// Used when AirconBot starts, after Reset and Run Now, after signing in
    /// and after Fix Problems. Runs automation if it should be acting now,
    /// otherwise just reads the aircon.
    func checkNow() async {
        if settings.automationEnabled && inAutomationWindow {
            await runAutomation()
        } else {
            await refresh()
        }
    }

    // MARK: Login

    @Published var needsSignIn = false
    private var lastSilentFailure: Date?
    private var signedOutNotified = false

    /// A working token and a fresh reading. If the saved token has run out,
    /// it signs in again in the background through HKUST single sign on.
    private func workingToken() async throws -> (String, FCUSettings) {
        if let saved = TokenProvider.savedToken() {
            do {
                let reading = try await AirconAPI(token: saved).read()
                tokenState = "Signed in"
                needsSignIn = false
                return (saved, reading)
            } catch APIError.invalidToken(_) {
                // Fall through and sign in again in the background.
            }
        }
        // Don't keep retrying a background sign-in that just failed.
        let recentlyFailed = lastSilentFailure.map { Date().timeIntervalSince($0) < 30 * 60 } ?? false
        if !recentlyFailed, let fresh = await SilentLogin.shared.refresh() {
            TokenProvider.save(fresh)
            lastSilentFailure = nil
            signedOutNotified = false
            log("TOKEN_RENEWED by signing in again in the background")
            let reading = try await AirconAPI(token: fresh).read()
            tokenState = "Signed in"
            needsSignIn = false
            return (fresh, reading)
        }
        if !recentlyFailed { lastSilentFailure = Date() }
        needsSignIn = true
        tokenState = "Signed out. Click Sign In."
        throw APIError.invalidToken("signed out")
    }

    /// Called by the sign-in window once the aircon site has given a token.
    func signedIn(with token: String) {
        TokenProvider.save(token)
        lastSilentFailure = nil
        signedOutNotified = false
        needsSignIn = false
        tokenState = "Signed in"
        log("SIGNED_IN through the sign-in window")
        Task { await checkNow() }
    }

    /// Signs in again in the background now, without waiting for the token to run out.
    func refreshLoginNow() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        tokenState = "Refreshing, this can take up to a minute…"
        log("LOGIN_REFRESH started by hand")
        if let fresh = await SilentLogin.shared.refresh() {
            TokenProvider.save(fresh)
            lastSilentFailure = nil
            needsSignIn = false
            tokenState = "Signed in"
            log("TOKEN_RENEWED by hand")
        } else if let saved = TokenProvider.savedToken(), await savedTokenWorks(saved) {
            // No new login, but the one AirconBot has still works.
            needsSignIn = false
            tokenState = "Signed in"
            log("LOGIN_REFRESH could not get a new login, the current one still works")
        } else {
            needsSignIn = true
            tokenState = "Could not sign in by itself. Click Sign In."
            log("LOGIN_REFRESH failed, sign in needed")
        }
    }

    /// True unless the server says the token is invalid. A server hiccup
    /// counts as working, since it says nothing about the login.
    private func savedTokenWorks(_ token: String) async -> Bool {
        do {
            _ = try await AirconAPI(token: token).read()
            return true
        } catch APIError.invalidToken(_) {
            return false
        } catch {
            return true
        }
    }

    /// Forgets the token and the saved HKUST sign-in for this app.
    func signOut() async {
        TokenProvider.clear()
        await WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
                                                      modifiedSince: .distantPast)
        current = nil
        needsSignIn = true
        tokenState = "Signed out"
        log("SIGNED_OUT")
    }

    // MARK: Reading

    func refresh() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            let (_, reading) = try await workingToken()
            current = reading
            lastCheck = Date()
            statusText = describe(reading)
        } catch {
            statusText = error.localizedDescription
        }
    }

    private func describe(_ s: FCUSettings) -> String {
        guard s.isComplete else { return "Server gave incomplete readings" }
        let room = s.temp.map { String(format: "%.1f°C", $0) } ?? "?"
        return "\(s.modeName), fan \(s.speed ?? 0), lights \((s.lighting ?? 0) == 1 ? "on" : "off"), room \(room)"
    }

    // MARK: Automation

    private func runAutomation() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        lastAutomationRun = Date()

        do {
            let (token, s) = try await workingToken()
            current = s
            lastCheck = Date()

            guard s.isComplete, let mode = s.mode, let enable = s.enable, let speed = s.speed,
                  let lights = s.lighting, let setpoint = s.setpoint else {
                log("NO_DATA server gave incomplete readings, nothing sent, will retry")
                setStatus("NO_DATA")
                return
            }
            if enable != 1 {
                log("COOLING_DISABLED by the system (Enable=\(enable)), nothing changed")
                setStatus("COOLING_DISABLED")
                return
            }

            let now = HKTime.minutes()
            let wantMode = settings.airconTarget.rawValue
            let fanActive = settings.fanRuleEnabled &&
                HKTime.inWindow(now, start: settings.fanRuleStart, end: settings.fanRuleEnd)
            let wantFan = fanActive ? settings.fanTarget : speed
            let wantLights: Int
            switch settings.lightsRule {
            case .leave: wantLights = lights
            case .keepOff: wantLights = 0
            case .keepOn: wantLights = 1
            }

            if mode == wantMode && speed == wantFan && lights == wantLights {
                if logNextResult {
                    log("FIRST_CHECK OK nothing to change, \(describe(s))")
                    logNextResult = false
                }
                setStatus("OK \(describe(s))")
                return
            }

            try await AirconAPI(token: token).write(lights: wantLights, mode: wantMode,
                                                    setpoint: setpoint, fan: wantFan)
            let before = "\(s.modeName) fan \(speed) lights \(lights)"
            logNextResult = false
            let result = await verify(token: token) {
                $0.mode == wantMode && $0.speed == wantFan && $0.lighting == wantLights
            }
            switch result {
            case .confirmed(let after):
                log("CHANGED was \(before), now \(after.modeName) fan \(after.speed ?? 0) lights \(after.lighting ?? 0)")
                setStatus("OK \(describe(after))")
            case .noReadings:
                log("UNVERIFIED change sent but readings came back empty, will check next run")
                setStatus("OK unverified")
            case .different(let after):
                log("CHANGE_FAILED was \(before), still \(after.modeName) fan \(after.speed ?? 0) lights \(after.lighting ?? 0)")
                setStatus("CHANGE_FAILED")
                notify("Could not change the aircon. Check the AirconBot log.")
            }
        } catch APIError.invalidToken(_) {
            log("SIGNED_OUT could not sign in again by itself")
            setStatus("SIGNED_OUT")
            if !signedOutNotified {
                signedOutNotified = true
                notify("AirconBot is signed out. Open AirconBot and click Sign In.")
            }
        } catch {
            log("ERROR \(error.localizedDescription)")
            setStatus("ERROR")
            failuresInARow += 1
            if failuresInARow >= 3 {
                await healAfterFailures()
                failuresInARow = 0
            }
            return
        }
        failuresInARow = 0
    }

    private enum VerifyResult {
        case confirmed(FCUSettings)
        case different(FCUSettings)
        case noReadings
    }

    /// Reads every 0.5 seconds until the change shows, for up to 20 seconds.
    /// Stops as soon as the aircon reports the new state.
    private func verify(token: String, _ ok: (FCUSettings) -> Bool) async -> VerifyResult {
        var lastComplete: FCUSettings?
        for _ in 0..<40 {
            try? await Task.sleep(nanoseconds: 500_000_000)
            if let s = try? await AirconAPI(token: token).read(attempts: 1), s.isComplete {
                current = s
                lastComplete = s
                if ok(s) { return .confirmed(s) }
            }
        }
        if let s = lastComplete { return .different(s) }
        return .noReadings
    }

    // MARK: Manual control

    /// Changes one or more settings by hand, keeping the rest as they are.
    func manualSet(mode: Int? = nil, fan: Int? = nil, lights: Int? = nil, setpointStep: Double? = nil) async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            let (token, s) = try await workingToken()
            guard s.isComplete, let m = s.mode, let sp = s.speed, let l = s.lighting, let set = s.setpoint else {
                statusText = "Server gave incomplete readings, try again in a moment"
                return
            }
            let newMode = mode ?? m
            let newFan = fan ?? sp
            let newLights = lights ?? l
            let newSet = min(30, max(20, set + (setpointStep ?? 0)))
            try await AirconAPI(token: token).write(lights: newLights, mode: newMode, setpoint: newSet, fan: newFan)
            log("MANUAL set mode \(newMode) fan \(newFan) lights \(newLights) temperature \(newSet)")
            let result = await verify(token: token) {
                $0.mode == newMode && $0.speed == newFan && $0.lighting == newLights
            }
            switch result {
            case .confirmed(let after): statusText = describe(after)
            case .different(let after): statusText = "Sent, but it still shows \(describe(after))"
            case .noReadings: statusText = "Sent. The server has not confirmed it yet"
            }
            lastCheck = Date()
        } catch {
            statusText = error.localizedDescription
        }
    }

    // MARK: Files and notifications

    private func setStatus(_ text: String) {
        statusText = text
        try? "\(HKTime.stamp()) \(text)\n".write(to: statusFile, atomically: true, encoding: .utf8)
    }

    func log(_ text: String) {
        pruneLog()
        let line = "\(HKTime.stamp()) \(text)"
        logLines.append(line)
        if logLines.count > 300 { logLines.removeFirst(logLines.count - 300) }
        let data = Data((line + "\n").utf8)
        if let handle = try? FileHandle(forWritingTo: logFile) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: logFile)
        }
    }

    private var lastPrune: Date?

    /// Deletes log lines older than the number of days in settings, when
    /// auto delete is on. Lines without a date are kept.
    func pruneLog(force: Bool = false) {
        guard settings.logAutoDeleteEnabled else { return }
        if !force, let last = lastPrune, Date().timeIntervalSince(last) < 3600 { return }
        lastPrune = Date()
        let days = max(1, settings.logKeepDays)
        let cutoff = HKTime.stamp(Date().addingTimeInterval(-TimeInterval(days) * 86400))
        func keep(_ line: Substring) -> Bool {
            // Lines start with "yyyy-MM-dd HH:mm:ss", which sorts as text.
            let prefix = line.prefix(19)
            guard prefix.count == 19, prefix.first?.isNumber == true else { return true }
            return String(prefix) >= cutoff
        }
        if let text = try? String(contentsOf: logFile, encoding: .utf8) {
            let lines = text.split(separator: "\n", omittingEmptySubsequences: true)
            let kept = lines.filter(keep)
            if kept.count < lines.count {
                let out = kept.isEmpty ? "" : kept.joined(separator: "\n") + "\n"
                try? out.write(to: logFile, atomically: true, encoding: .utf8)
            }
        }
        logLines = logLines.filter { keep(Substring($0)) }
    }

    private func loadLog() {
        guard let text = try? String(contentsOf: logFile, encoding: .utf8) else { return }
        logLines = Array(text.split(separator: "\n").suffix(300).map(String.init))
    }

    private func notify(_ message: String) {
        guard settings.notificationsEnabled else { return }
        let content = UNMutableNotificationContent()
        content.title = "AirconBot"
        content.body = message
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { _ in }
    }

    // MARK: Check and fix

    /// A one-click fix shown next to a check that is not OK.
    enum CheckAction {
        case turnOnLaunchAtLogin
        case turnOnNotifications
    }

    struct CheckItem: Identifiable {
        let id = UUID()
        let name: String
        let ok: Bool
        let detail: String
        var action: CheckAction? = nil
    }

    /// Runs the one-click fix for a check, then checks again.
    func perform(_ action: CheckAction) async {
        switch action {
        case .turnOnLaunchAtLogin:
            setLaunchAtLogin(true)
            if launchAtLogin { log("OPEN_AT_LOGIN turned on") }
        case .turnOnNotifications:
            await turnOnNotifications()
        }
        await runChecks()
    }

    /// Asks macOS for notification permission. If it was turned down before,
    /// macOS won't ask again, so this opens AirconBot's page in System Settings.
    func turnOnNotifications() async {
        settings.notificationsEnabled = true
        let center = UNUserNotificationCenter.current()
        var status = await center.notificationSettings().authorizationStatus
        if status == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
            status = await center.notificationSettings().authorizationStatus
        }
        if status == .authorized || status == .provisional {
            log("NOTIFICATIONS allowed")
            return
        }
        let id = Bundle.main.bundleIdentifier ?? ""
        let urls = [
            "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(id)",
            "x-apple.systempreferences:com.apple.Notifications-Settings.extension",
            "x-apple.systempreferences:com.apple.preference.notifications"
        ]
        for s in urls {
            if let url = URL(string: s), NSWorkspace.shared.open(url) { break }
        }
    }

    @Published var checks: [CheckItem] = []
    @Published var checking = false
    private var lastAutomationRun: Date?
    private var failuresInARow = 0

    /// Looks at everything AirconBot needs and reports what is working.
    func runChecks() async {
        checking = true
        defer { checking = false }
        var items: [CheckItem] = []

        // Internet and the aircon website
        var head = URLRequest(url: AirconSite.home)
        head.httpMethod = "HEAD"
        head.timeoutInterval = 15
        let response = try? await URLSession.shared.data(for: head)
        let online = response?.1 is HTTPURLResponse
        items.append(CheckItem(name: "Internet and Aircon Website", ok: online,
                               detail: online ? "Reachable" : "Could not reach w5.ab.ust.hk. Check this Mac's internet connection."))

        // Login
        var reading: FCUSettings?
        var loginOK = false
        var loginDetail = "No saved login. Sign in once."
        if let t = TokenProvider.savedToken() {
            do {
                reading = try await AirconAPI(token: t).read()
                loginOK = true
                loginDetail = "Saved login works"
            } catch APIError.invalidToken(_) {
                loginDetail = "Saved login has run out. Fix Problems will get a new one."
            } catch {
                loginDetail = error.localizedDescription
            }
        }
        items.append(CheckItem(name: "Login", ok: loginOK, detail: loginDetail))

        // Aircon readings
        if let r = reading {
            items.append(CheckItem(name: "Aircon Readings", ok: r.isComplete,
                                   detail: r.isComplete ? describe(r) : "The website left some readings out. This usually fixes itself."))
            if r.isComplete {
                current = r
                lastCheck = Date()
            }
            if r.enable == 0 {
                items.append(CheckItem(name: "Cooling Allowed", ok: false,
                                       detail: "The hall system has cooling switched off for your room, for example because the balance has run out. AirconBot cannot change this."))
            }
        }

        // Automation timer
        if !settings.automationEnabled {
            items.append(CheckItem(name: "Automation", ok: true, detail: "Paused"))
        } else {
            let timerOK = timer?.isValid == true
            var autoOK = timerOK
            var detail = timerOK ? "Checking every \(settings.intervalMinutes) min" : "The timer has stopped"
            if timerOK && inAutomationWindow {
                let limit = TimeInterval(settings.intervalMinutes * 60 * 2 + 120)
                if let last = lastAutomationRun, Date().timeIntervalSince(last) > limit {
                    autoOK = false
                    detail = "Has not checked for \(Int(Date().timeIntervalSince(last) / 60)) min"
                }
            }
            if !inAutomationWindow { detail += ". Waiting for \(HKTime.clock(settings.startMinutes))" }
            items.append(CheckItem(name: "Automation", ok: autoOK, detail: detail))
        }

        // Open at login
        launchAtLogin = (SMAppService.mainApp.status == .enabled)
        items.append(CheckItem(name: "Open at Login", ok: launchAtLogin,
                               detail: launchAtLogin ? "On" : "Off. AirconBot won't start by itself after the Mac restarts.",
                               action: launchAtLogin ? nil : .turnOnLaunchAtLogin))

        // Notifications
        let note = await UNUserNotificationCenter.current().notificationSettings()
        let notesOK = note.authorizationStatus == .authorized || note.authorizationStatus == .provisional
        let notesDetail: String
        switch note.authorizationStatus {
        case .authorized, .provisional: notesDetail = "Allowed"
        case .notDetermined: notesDetail = "Not asked yet. Click Turn On and choose Allow."
        default: notesDetail = "Not allowed. Turn On opens System Settings › Notifications › AirconBot, where you switch on Allow notifications."
        }
        items.append(CheckItem(name: "Notifications", ok: notesOK, detail: notesDetail,
                               action: notesOK ? nil : .turnOnNotifications))

        checks = items
    }

    /// Tries to fix what can be fixed. Returns true when you need to sign in by hand.
    @discardableResult
    func fixProblems() async -> Bool {
        checking = true
        log("FIX started")
        reschedule()

        var needsManual = false
        var tokenWorks = false
        if let t = TokenProvider.savedToken(), (try? await AirconAPI(token: t).read()) != nil {
            tokenWorks = true
        }
        if !tokenWorks {
            if let fresh = await SilentLogin.shared.refresh() {
                TokenProvider.save(fresh)
                lastSilentFailure = nil
                signedOutNotified = false
                needsSignIn = false
                tokenState = "Signed in"
                log("FIX got a fresh login")
            } else {
                needsSignIn = true
                needsManual = true
                tokenState = "Signed out. Click Sign In."
                log("FIX could not sign in by itself, opening the sign-in window")
            }
        }
        failuresInARow = 0
        checking = false
        if !needsManual { await checkNow() }
        await runChecks()
        return needsManual
    }

    /// Called when automation fails several times in a row.
    private func healAfterFailures() async {
        log("SELF_FIX after \(failuresInARow) failed checks in a row")
        reschedule()
        if let t = TokenProvider.savedToken(), (try? await AirconAPI(token: t).read()) != nil {
            return
        }
        if let fresh = await SilentLogin.shared.refresh() {
            TokenProvider.save(fresh)
            log("SELF_FIX got a fresh login")
        } else {
            notify("AirconBot keeps failing. Open AirconBot and click Fix Problems.")
        }
    }

    /// Quits and opens AirconBot again.
    func restartApp() {
        log("RESTART by hand")
        let path = Bundle.main.bundlePath.replacingOccurrences(of: "\"", with: "\\\"")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1; /usr/bin/open \"\(path)\""]
        try? p.run()
        NSApp.terminate(nil)
    }

    // MARK: Mac settings

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            statusText = "Launch at login could not be changed (\(error.localizedDescription))"
        }
        launchAtLogin = (SMAppService.mainApp.status == .enabled)
    }
}
