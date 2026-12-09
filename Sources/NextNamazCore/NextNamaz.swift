// The logic of the menu bar app, without AppKit, so `swift test` covers it.
// It mirrors nextnamaz-gnome's nextnamaz.js.

import Foundation

public struct Prayer: Equatable, Sendable {
    public let id: String
    public let name: String
    public let notify: Bool
}

public let prayers: [Prayer] = [
    Prayer(id: "fajr", name: "Fajr", notify: true),
    Prayer(id: "sunrise", name: "Sunrise", notify: false),
    Prayer(id: "dhuhr", name: "Dhuhr", notify: true),
    Prayer(id: "asr", name: "Asr", notify: true),
    Prayer(id: "maghrib", name: "Maghrib", notify: true),
    Prayer(id: "isha", name: "Isha", notify: true),
]

public let notifyMinutes = 20
public let defaultOrigin = "https://www.nextnamaz.com"

/// Times fetched on an earlier day are still shown for a while when NextNamaz
/// cannot be reached: they move by a minute or two a day.
let maxStaleDays = 3

private let uuid = "[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}"

public struct Screen: Equatable, Sendable {
    public let origin: String
    public let id: String

    public var timesURL: URL { URL(string: "\(origin)/api/screens/\(id)/times")! }
}

/// A screen from the link its owner copies out of NextNamaz: the TV link
/// (https://www.nextnamaz.com/tv/<id>), the settings link (/s/<id>) or the bare
/// id. Plain http is only accepted for a server on this computer, since the id
/// is the screen's password.
public func parseScreenLink(_ text: String) -> Screen? {
    let link = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if link.range(of: "^\(uuid)$", options: [.regularExpression, .caseInsensitive]) != nil {
        return Screen(origin: defaultOrigin, id: link.lowercased())
    }

    let pattern = "^(https?)://([a-z0-9.-]+(?::[0-9]+)?)/(?:tv|s)/(\(uuid))/?(?:[?#].*)?$"
    guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
          let match = regex.firstMatch(in: link, range: NSRange(link.startIndex..., in: link)),
          let schemeRange = Range(match.range(at: 1), in: link),
          let hostRange = Range(match.range(at: 2), in: link),
          let idRange = Range(match.range(at: 3), in: link)
    else { return nil }

    let scheme = link[schemeRange].lowercased()
    let host = link[hostRange].lowercased()
    let hostname = host.split(separator: ":").first.map(String.init) ?? host
    let local = hostname == "localhost" || hostname == "127.0.0.1"
    if scheme == "http" && !local {
        return nil
    }
    return Screen(origin: "\(scheme)://\(host)", id: link[idRange].lowercased())
}

public typealias Times = [String: String]

public struct TimesError: Error, Equatable {
    public let missing: String
}

/// The body of GET /api/screens/<id>/times: {"times": {"fajr": "06:40", ...}}.
public func parseTimes(_ data: Data) throws -> Times {
    let object = try JSONSerialization.jsonObject(with: data)
    let times = (object as? [String: Any])?["times"] as? [String: Any]
    var out: Times = [:]
    for prayer in prayers {
        guard let value = times?[prayer.id] as? String,
              value.range(of: "^([01][0-9]|2[0-3]):[0-5][0-9]$", options: .regularExpression) != nil
        else { throw TimesError(missing: prayer.id) }
        out[prayer.id] = value
    }
    return out
}

/// The last answer from NextNamaz, kept so the menu bar has times when offline.
public struct Stored: Codable, Equatable, Sendable {
    public var screen: String
    public var date: String
    public var fetchedAt: Date
    public var times: Times

    public init(screen: String, date: String, fetchedAt: Date, times: Times) {
        self.screen = screen
        self.date = date
        self.fetchedAt = fetchedAt
        self.times = times
    }
}

public func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
    let c = calendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
}

public struct Slot: Equatable, Sendable {
    public let prayer: Prayer
    public let hhmm: String
    public let time: Date
}

public struct Schedule: Equatable, Sendable {
    public let slots: [Slot]
    /// Tomorrow's Fajr, for the hours after Isha.
    public let nextFajr: Slot
}

private func at(_ now: Date, dayOffset: Int, _ hhmm: String, calendar: Calendar) -> Date? {
    let parts = hhmm.split(separator: ":").compactMap { Int($0) }
    guard parts.count == 2,
          let day = calendar.date(byAdding: .day, value: dayOffset, to: calendar.startOfDay(for: now))
    else { return nil }
    return calendar.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: day)
}

/// Today's times as Dates, plus tomorrow's Fajr. nil when nothing was fetched
/// yet or the last answer is too old to show.
public func schedule(_ stored: Stored?, now: Date, calendar: Calendar = .current) -> Schedule? {
    guard let stored else { return nil }
    let parts = stored.date.split(separator: "-").compactMap { Int($0) }
    guard parts.count == 3,
          let then = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])),
          let age = calendar.dateComponents([.day], from: then, to: calendar.startOfDay(for: now)).day,
          abs(age) <= maxStaleDays
    else { return nil }

    var slots: [Slot] = []
    for prayer in prayers {
        guard let hhmm = stored.times[prayer.id], let time = at(now, dayOffset: 0, hhmm, calendar: calendar)
        else { return nil }
        slots.append(Slot(prayer: prayer, hhmm: hhmm, time: time))
    }
    // Tomorrow's Fajr is not known until tomorrow: today's is a minute or two
    // off, and is replaced by the real one after midnight.
    guard let fajr = stored.times["fajr"], let tomorrow = at(now, dayOffset: 1, fajr, calendar: calendar)
    else { return nil }
    return Schedule(slots: slots, nextFajr: Slot(prayer: prayers[0], hhmm: fajr, time: tomorrow))
}

/// The next time still ahead of now. index is -1 when it is tomorrow's Fajr.
public func nextPrayer(_ schedule: Schedule, now: Date) -> (index: Int, slot: Slot) {
    if let index = schedule.slots.firstIndex(where: { $0.time > now }) {
        return (index, schedule.slots[index])
    }
    return (-1, schedule.nextFajr)
}

/// "00:36" for 35 min 38 s left: rounded up, so it reads 00:00 only at the time itself.
public func countdown(to target: Date, from now: Date) -> String {
    let minutes = max(0, Int((target.timeIntervalSince(now) / 60).rounded(.up)))
    return String(format: "%02d:%02d", minutes / 60, minutes % 60)
}

/// Prayers whose reminder falls in the window (minutes - 1, minutes] before them.
/// The app checks every few seconds, so each reminder is seen once.
public func dueReminders(_ schedule: Schedule, now: Date, minutes: Int = notifyMinutes) -> [Slot] {
    (schedule.slots + [schedule.nextFajr]).filter { slot in
        let secondsLeft = slot.time.timeIntervalSince(now)
        return slot.prayer.notify && secondsLeft > Double((minutes - 1) * 60) && secondsLeft <= Double(minutes * 60)
    }
}
