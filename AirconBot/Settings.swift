import Foundation
import SwiftUI

/// What to do with the room lights while automation runs.
enum LightsRule: String, CaseIterable, Identifiable {
    case leave, keepOff, keepOn
    var id: String { rawValue }
    var label: String {
        switch self {
        case .leave: return "Leave As Is"
        case .keepOff: return "Keep Off"
        case .keepOn: return "Keep On"
        }
    }
}

/// The aircon mode automation keeps the unit in. It never turns it off.
enum AirconTarget: Int, CaseIterable, Identifiable {
    case cooling = 2
    case fanOnly = 3
    var id: Int { rawValue }
    var label: String { self == .cooling ? "Cooling" : "Fan Only" }
}

/// Which panel opens from the menu bar icon.
enum MenuBarStyle: String, CaseIterable, Identifiable {
    case full, simple
    var id: String { rawValue }
    var label: String { self == .full ? "Full" : "Simple" }
}

/// One of the four places to keep a set of settings.
enum SettingsSlot: String, CaseIterable, Identifiable {
    case standard = "default", one = "1", two = "2", three = "3"
    var id: String { rawValue }
    var label: String {
        switch self {
        case .standard: return "Default"
        case .one: return "Settings 1"
        case .two: return "Settings 2"
        case .three: return "Settings 3"
        }
    }
    var storeKey: String { "savedSettings.\(rawValue)" }
}

/// A saved copy of the settings. It holds everything except the Automation
/// switch and the Mac section (open at login, menu bar panel, descriptions).
struct SavedSettings: Codable, Equatable {
    var startMinutes: Int
    var endMinutes: Int
    /// Missing in settings saved before version 1.22, which means off.
    var allDay: Bool?
    var airconTarget: Int
    var fanRuleEnabled: Bool
    var fanTarget: Int
    var fanStartMinutes: Int
    var fanEndMinutes: Int
    var fanSameAsAircon: Bool
    var lightsRule: String
    var intervalMinutes: Int
    var notificationsEnabled: Bool
    var logAutoDeleteEnabled: Bool
    var logKeepDays: Int
    var savedAt: Date
}

/// All app settings, saved in UserDefaults so they survive restarts.
@MainActor
final class AppSettings: ObservableObject {
    private let store = UserDefaults.standard

    @Published var automationEnabled: Bool { didSet { store.set(automationEnabled, forKey: "automationEnabled") } }
    /// Automation window, in minutes after midnight, Hong Kong time.
    @Published var startMinutes: Int { didSet { store.set(startMinutes, forKey: "startMinutes") } }
    @Published var endMinutes: Int { didSet { store.set(endMinutes, forKey: "endMinutes") } }
    /// When on, automation runs all day and the start and end times are not used.
    @Published var allDay: Bool { didSet { store.set(allDay, forKey: "allDay") } }
    @Published var airconTarget: AirconTarget { didSet { store.set(airconTarget.rawValue, forKey: "airconTarget") } }

    @Published var fanRuleEnabled: Bool { didSet { store.set(fanRuleEnabled, forKey: "fanRuleEnabled") } }
    @Published var fanTarget: Int { didSet { store.set(fanTarget, forKey: "fanTarget") } }
    @Published var fanStartMinutes: Int { didSet { store.set(fanStartMinutes, forKey: "fanStartMinutes") } }
    @Published var fanEndMinutes: Int { didSet { store.set(fanEndMinutes, forKey: "fanEndMinutes") } }
    /// When on, the fan rule uses the automation hours instead of its own.
    @Published var fanSameAsAircon: Bool { didSet { store.set(fanSameAsAircon, forKey: "fanSameAsAircon") } }

    /// The hours the fan rule actually uses. The same start and end means all day.
    var fanRuleStart: Int { fanSameAsAircon ? (allDay ? 0 : startMinutes) : fanStartMinutes }
    var fanRuleEnd: Int { fanSameAsAircon ? (allDay ? 0 : endMinutes) : fanEndMinutes }

    /// "24 hours" or "6:00pm to 7:00am".
    var hoursText: String {
        allDay ? "24 hours" : "\(HKTime.clock(startMinutes)) to \(HKTime.clock(endMinutes))"
    }

    /// "24 hours" or "6:00pm to 3:00am", for the fan rule.
    var fanHoursText: String {
        fanRuleStart == fanRuleEnd ? "24 hours" : "\(HKTime.clock(fanRuleStart)) to \(HKTime.clock(fanRuleEnd))"
    }

    @Published var lightsRule: LightsRule { didSet { store.set(lightsRule.rawValue, forKey: "lightsRule") } }
    /// How often automation checks the aircon, in minutes.
    @Published var intervalMinutes: Int { didSet { store.set(intervalMinutes, forKey: "intervalMinutes") } }
    @Published var notificationsEnabled: Bool { didSet { store.set(notificationsEnabled, forKey: "notificationsEnabled") } }
    /// Deletes log lines older than `logKeepDays` days.
    @Published var logAutoDeleteEnabled: Bool { didSet { store.set(logAutoDeleteEnabled, forKey: "logAutoDeleteEnabled") } }
    @Published var logKeepDays: Int { didSet { store.set(logKeepDays, forKey: "logKeepDays") } }
    @Published var menuBarStyle: MenuBarStyle { didSet { store.set(menuBarStyle.rawValue, forKey: "menuBarStyle") } }
    /// Shows the small grey help texts under each section.
    @Published var showDescriptions: Bool { didSet { store.set(showDescriptions, forKey: "showDescriptions") } }
    /// The saved sets of settings. A slot is missing until something is saved to it.
    @Published private(set) var savedSlots: [SettingsSlot: SavedSettings] = [:]

    init() {
        let saved = UserDefaults.standard
        func int(_ key: String, _ fallback: Int) -> Int {
            (saved.object(forKey: key) as? NSNumber)?.intValue ?? fallback
        }
        func bool(_ key: String, _ fallback: Bool) -> Bool {
            (saved.object(forKey: key) as? NSNumber)?.boolValue ?? fallback
        }
        automationEnabled = bool("automationEnabled", true)
        startMinutes = int("startMinutes", 18 * 60)        // 6:00pm
        endMinutes = int("endMinutes", 7 * 60)              // 7:00am
        allDay = bool("allDay", false)
        airconTarget = AirconTarget(rawValue: int("airconTarget", 2)) ?? .cooling
        fanRuleEnabled = bool("fanRuleEnabled", true)
        fanTarget = int("fanTarget", 3)
        fanStartMinutes = int("fanStartMinutes", 18 * 60)  // 6:00pm
        fanEndMinutes = int("fanEndMinutes", 3 * 60)        // 3:00am
        fanSameAsAircon = bool("fanSameAsAircon", true)
        lightsRule = LightsRule(rawValue: saved.string(forKey: "lightsRule") ?? "") ?? .leave
        intervalMinutes = int("intervalMinutes", 5)
        notificationsEnabled = bool("notificationsEnabled", true)
        logAutoDeleteEnabled = bool("logAutoDeleteEnabled", true)
        logKeepDays = int("logKeepDays", 7)
        menuBarStyle = MenuBarStyle(rawValue: saved.string(forKey: "menuBarStyle") ?? "") ?? .full
        showDescriptions = bool("showDescriptions", false)

        for slot in SettingsSlot.allCases {
            if let data = saved.data(forKey: slot.storeKey),
               let s = try? JSONDecoder().decode(SavedSettings.self, from: data) {
                savedSlots[slot] = s
            }
        }
        // The first time, keep the settings in use as the Default.
        if savedSlots[.standard] == nil { save(to: .standard) }
    }

    /// The current settings, ready to save.
    func snapshot() -> SavedSettings {
        SavedSettings(startMinutes: startMinutes, endMinutes: endMinutes, allDay: allDay,
                      airconTarget: airconTarget.rawValue,
                      fanRuleEnabled: fanRuleEnabled, fanTarget: fanTarget,
                      fanStartMinutes: fanStartMinutes, fanEndMinutes: fanEndMinutes,
                      fanSameAsAircon: fanSameAsAircon, lightsRule: lightsRule.rawValue,
                      intervalMinutes: intervalMinutes, notificationsEnabled: notificationsEnabled,
                      logAutoDeleteEnabled: logAutoDeleteEnabled, logKeepDays: logKeepDays,
                      savedAt: Date())
    }

    func save(to slot: SettingsSlot) {
        let s = snapshot()
        savedSlots[slot] = s
        if let data = try? JSONEncoder().encode(s) { store.set(data, forKey: slot.storeKey) }
    }

    /// Puts a saved set of settings in place. Returns false if the slot is empty.
    @discardableResult
    func load(_ slot: SettingsSlot) -> Bool {
        guard let s = savedSlots[slot] else { return false }
        startMinutes = s.startMinutes
        endMinutes = s.endMinutes
        allDay = s.allDay ?? false
        airconTarget = AirconTarget(rawValue: s.airconTarget) ?? .cooling
        fanRuleEnabled = s.fanRuleEnabled
        fanTarget = min(3, max(1, s.fanTarget))
        fanStartMinutes = s.fanStartMinutes
        fanEndMinutes = s.fanEndMinutes
        fanSameAsAircon = s.fanSameAsAircon
        lightsRule = LightsRule(rawValue: s.lightsRule) ?? .leave
        intervalMinutes = min(60, max(1, s.intervalMinutes))
        notificationsEnabled = s.notificationsEnabled
        logAutoDeleteEnabled = s.logAutoDeleteEnabled
        logKeepDays = min(365, max(1, s.logKeepDays))
        return true
    }

    /// True when the settings in use match the saved slot.
    func matches(_ slot: SettingsSlot) -> Bool {
        guard var s = savedSlots[slot] else { return false }
        var now = snapshot()
        s.savedAt = .distantPast
        s.allDay = s.allDay ?? false
        now.savedAt = .distantPast
        return s == now
    }
}

/// Time helpers. Everything runs on Hong Kong time, where the aircon is.
enum HKTime {
    static let zone = TimeZone(identifier: "Asia/Hong_Kong")!

    static var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        return cal
    }

    static func minutes(from date: Date = Date()) -> Int {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    static func date(fromMinutes m: Int) -> Date {
        calendar.startOfDay(for: Date()).addingTimeInterval(TimeInterval(m * 60))
    }

    /// True when `now` is inside the window. Windows may cross midnight.
    static func inWindow(_ now: Int, start: Int, end: Int) -> Bool {
        if start == end { return true }
        if start < end { return now >= start && now < end }
        return now >= start || now < end
    }

    static func clock(_ m: Int) -> String {
        let h = m / 60, min = m % 60
        let h12 = h % 12 == 0 ? 12 : h % 12
        return String(format: "%d:%02d%@", h12, min, h < 12 ? "am" : "pm")
    }

    static func stamp(_ date: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = zone
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f.string(from: date)
    }
}
