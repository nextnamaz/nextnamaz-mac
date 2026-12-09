import AppKit
import NextNamazCore
import os
import ServiceManagement
import UserNotifications

// Logs carry counts, times and states, never the screen link: it is the screen's password.
private let log = Logger(subsystem: "com.nextnamaz.menubar", category: "app")

private let linkKey = "screenLink"
private let storedKey = "stored"
private let loginOfferedKey = "loginItemOffered"

private let tickSeconds: TimeInterval = 5
// The screen's settings can change any time, so its times are read again
// every half hour; a failed read is tried again after five minutes.
private let refreshSeconds: TimeInterval = 30 * 60
private let retrySeconds: TimeInterval = 5 * 60

private let symbols = [
    "fajr": "sun.haze", "sunrise": "sunrise", "dhuhr": "sun.max",
    "asr": "sun.min", "maghrib": "sunset", "isha": "moon.stars",
]

private enum Problem {
    case noLink, badLink, notFound, offline

    var text: String {
        switch self {
        case .noLink: return "Add your NextNamaz screen link…"
        case .badLink: return "That is not a NextNamaz screen link"
        case .notFound: return "Screen not found: check the link"
        case .offline: return "Cannot reach NextNamaz right now"
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, UNUserNotificationCenterDelegate {
    private let defaults = UserDefaults.standard
    private var statusItem: NSStatusItem!
    private let menu = NSMenu()
    private let problemItem = NSMenuItem()
    private var rowItems: [NSMenuItem] = []
    private let loginItem = NSMenuItem()
    private var timer: Timer?

    private var screen: Screen?
    private var stored: Stored?
    private var problem: Problem?
    private var fetching = false
    private var lastAttempt = Date.distantPast
    private var reminded = Set<String>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        installEditMenu()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        statusItem.button?.title = "NextNamaz"
        buildMenu()
        statusItem.menu = menu

        UNUserNotificationCenter.current().delegate = self
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
            log.notice("notifications allowed: \(granted, privacy: .public)")
        }

        stored = loadStored()
        readLink()
        timer = Timer.scheduledTimer(timeInterval: tickSeconds, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        timer?.tolerance = 1

        if screen == nil {
            DispatchQueue.main.async { self.askForLink() }
        }
    }

    // MARK: menu

    private func buildMenu() {
        menu.delegate = self
        menu.autoenablesItems = false

        problemItem.target = self
        problemItem.action = #selector(askForLink)
        menu.addItem(problemItem)

        for prayer in prayers {
            let item = NSMenuItem()
            item.image = NSImage(systemSymbolName: symbols[prayer.id] ?? "clock", accessibilityDescription: prayer.name)
            // Rows are enabled so they read in full colour; choosing one does nothing.
            item.target = self
            item.action = #selector(noop)
            item.attributedTitle = rowTitle(prayer.name, "--:--", isNext: false)
            menu.addItem(item)
            rowItems.append(item)
        }

        menu.addItem(.separator())
        let change = menu.addItem(withTitle: "Change screen link…", action: #selector(askForLink), keyEquivalent: "")
        change.target = self
        loginItem.title = "Open at login"
        loginItem.target = self
        loginItem.action = #selector(toggleLogin)
        menu.addItem(loginItem)
        menu.addItem(.separator())
        let quit = menu.addItem(withTitle: "Quit NextNamaz", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
    }

    private func rowTitle(_ name: String, _ hhmm: String, isNext: Bool) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.tabStops = [NSTextTab(textAlignment: .right, location: 150)]
        let size = NSFont.menuFont(ofSize: 0).pointSize
        return NSAttributedString(string: "\(name)\t\(hhmm)", attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: isNext ? .bold : .regular),
            .foregroundColor: isNext ? NSColor.labelColor : NSColor.secondaryLabelColor,
            .paragraphStyle: style,
        ])
    }

    @objc private func noop() {}

    func menuWillOpen(_ menu: NSMenu) {
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        tick()
    }

    /// An app without a menu bar of its own has no Edit menu, and without one
    /// ⌘V does nothing in the link field. This one is never shown.
    private func installEditMenu() {
        let main = NSMenu()
        let editItem = NSMenuItem()
        main.addItem(editItem)
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        NSApp.mainMenu = main
    }

    // MARK: the screen link

    @objc private func askForLink() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Your NextNamaz screen"
        alert.informativeText = "Paste the link of your NextNamaz screen: its TV link (…/tv/…) or its settings link (…/s/…). " +
            "The menu bar then shows the same times as that screen.\n\nNo screen yet? Choose Get a link to set one up on nextnamaz.com."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 360, height: 24))
        field.placeholderString = "https://www.nextnamaz.com/tv/…"
        field.stringValue = defaults.string(forKey: linkKey) ?? ""
        alert.accessoryView = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Get a link")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field

        switch alert.runModal() {
        case .alertFirstButtonReturn:
            let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard parseScreenLink(text) != nil else {
                let wrong = NSAlert()
                wrong.messageText = "That is not a NextNamaz screen link"
                wrong.informativeText = "Copy the address of your screen's TV page or settings page, for example https://www.nextnamaz.com/tv/…"
                wrong.runModal()
                askForLink()
                return
            }
            defaults.set(text, forKey: linkKey)
            readLink()
            offerLoginItemOnce()
        case .alertSecondButtonReturn:
            NSWorkspace.shared.open(URL(string: "\(defaultOrigin)/s")!)
        default:
            break
        }
    }

    private func readLink() {
        let link = defaults.string(forKey: linkKey) ?? ""
        screen = parseScreenLink(link)
        if screen != nil {
            problem = nil
        } else {
            problem = link.isEmpty ? .noLink : .badLink
        }
        if stored?.screen != screen?.id {
            stored = nil
        }
        lastAttempt = .distantPast
        tick()
    }

    // MARK: open at login

    /// The first time a link is saved the app opens at login from then on, as a
    /// clock in the menu bar should; the menu turns it off.
    private func offerLoginItemOnce() {
        guard !defaults.bool(forKey: loginOfferedKey) else { return }
        defaults.set(true, forKey: loginOfferedKey)
        do {
            try SMAppService.mainApp.register()
        } catch {
            log.error("could not open at login: \(error.localizedDescription, privacy: .public)")
        }
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            log.error("could not change open at login: \(error.localizedDescription, privacy: .public)")
        }
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    // MARK: every few seconds

    @objc private func tick() {
        let now = Date()
        maybeFetch(now)

        let sched = schedule(stored, now: now)
        problemItem.title = problem?.text ?? ""
        problemItem.isHidden = sched != nil || problem == nil
        rowItems.forEach { $0.isHidden = sched == nil }
        guard let sched else {
            statusItem.button?.title = screen != nil && problem == nil ? "NextNamaz …" : "NextNamaz"
            return
        }

        let next = nextPrayer(sched, now: now)
        statusItem.button?.title = "\(next.slot.prayer.name) in \(countdown(to: next.slot.time, from: now))"

        // After Isha the next one is tomorrow's Fajr, so the Fajr row is marked.
        let marked = next.index == -1 ? 0 : next.index
        for (i, slot) in sched.slots.enumerated() {
            rowItems[i].attributedTitle = rowTitle(slot.prayer.name, slot.hhmm, isNext: i == marked)
        }

        for slot in dueReminders(sched, now: now) {
            let key = "\(dayKey(slot.time))-\(slot.prayer.id)"
            guard !reminded.contains(key) else { continue }
            reminded.insert(key)
            let content = UNMutableNotificationContent()
            content.title = "\(slot.prayer.name) in \(notifyMinutes) minutes"
            content.body = "\(slot.prayer.name) is at \(slot.hhmm)"
            content.sound = .default
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: key, content: content, trigger: nil))
            log.notice("reminder: \(slot.prayer.id, privacy: .public)")
        }
    }

    // MARK: reading the screen's times

    private func maybeFetch(_ now: Date) {
        guard !fetching, let screen else { return }
        let fresh = stored?.screen == screen.id && stored?.date == dayKey(now) &&
            Date().timeIntervalSince(stored?.fetchedAt ?? .distantPast) < refreshSeconds
        if fresh || Date().timeIntervalSince(lastAttempt) < retrySeconds {
            return
        }
        fetch(screen, now: now)
    }

    private func fetch(_ screen: Screen, now: Date) {
        fetching = true
        lastAttempt = Date()
        var request = URLRequest(url: screen.timesURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        request.setValue("NextNamaz-Mac/\(version)", forHTTPHeaderField: "User-Agent")

        Task {
            defer {
                fetching = false
                tick()
                let label = statusItem.button?.title ?? ""
                log.notice("label: \(label, privacy: .public)")
            }
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                // The link may have changed while this was on its way.
                guard self.screen == screen else { return }
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if status == 404 {
                    problem = .notFound
                    stored = nil
                    defaults.removeObject(forKey: storedKey)
                    log.notice("screen not found")
                    return
                }
                guard status == 200 else {
                    problem = .offline
                    log.error("NextNamaz answered \(status, privacy: .public)")
                    return
                }
                let times = try parseTimes(data)
                let fresh = Stored(screen: screen.id, date: dayKey(now), fetchedAt: Date(), times: times)
                stored = fresh
                problem = nil
                saveStored(fresh)
                let summary = prayers.map { "\($0.id) \(times[$0.id] ?? "")" }.joined(separator: " ")
                log.notice("times: \(summary, privacy: .public)")
            } catch {
                guard self.screen == screen else { return }
                problem = .offline
                log.error("could not read the screen's times: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func loadStored() -> Stored? {
        guard let data = defaults.data(forKey: storedKey) else { return nil }
        return try? JSONDecoder().decode(Stored.self, from: data)
    }

    private func saveStored(_ stored: Stored) {
        if let data = try? JSONEncoder().encode(stored) {
            defaults.set(data, forKey: storedKey)
        }
    }

    // MARK: notifications

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}
