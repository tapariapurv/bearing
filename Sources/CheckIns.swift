import SwiftUI
import UserNotifications

// MARK: - Check-ins: optional pings that ask what you just did and log it under Actual. Off by default.

/// What you said you did in one stretch. Kept apart from focus sessions so focus stats stay honest; a goal's hours count both.
struct CheckIn: Codable, Identifiable, Hashable {
    var id = UUID()
    var title = ""
    var goalID: UUID?          // nil: nothing important
    var start = Date()
    var seconds = 0.0
    var end: Date { start.addingTimeInterval(seconds) }
}

@MainActor final class CheckIns: NSObject, UNUserNotificationCenterDelegate {
    static let shared = CheckIns()
    nonisolated static let category = "checkin"
    // On and interval are per device, so a Mac and a phone on the same account don't both ping.
    static var on: Bool { UserDefaults.standard.bool(forKey: "checkin.on") }
    static var minutes: Int { let m = UserDefaults.standard.integer(forKey: "checkin.minutes"); return m > 0 ? m : 15 }
    private var lastSlot = Date()
    private var center: UNUserNotificationCenter { .current() }

    /// The next ping times: clock-aligned (2:00, 2:15…), only inside the day's hours. The first comes one interval after the day starts.
    nonisolated static func slots(after now: Date, every m: Int, from: Int, to: Int, limit: Int) -> [Date] {
        var out: [Date] = []
        for d in 0..<3 {
            let day = now.startOfDay.adding(days: d)
            for t in stride(from: from * 60 + m, through: to * 60, by: m) {
                guard out.count < limit else { return out }
                if let x = Calendar.current.date(byAdding: .minute, value: t, to: day), x > now { out.append(x) }
            }
        }
        return out
    }
    private func slots(after d: Date, limit: Int) -> [Date] {
        let p = Store.shared.data.prefs
        return Self.slots(after: d, every: Self.minutes, from: p.dayStart ?? 9, to: p.dayEnd ?? 19, limit: limit)
    }

    /// Call at launch, before the app finishes starting, so answers given while it was closed arrive.
    func start() { center.delegate = self; refresh() }

    /// Re-reads the setting. iOS can't run in the background, so its pings are queued ahead; the Mac app is always running and sends each one from tick().
    // ponytail: iOS holds 64 pending notifications, half kept for task reminders, so about 5 to 7 hours of pings; opening the app or answering one refills the queue
    func refresh() {
        guard !Store.isTesting else { return }
        lastSlot = Date()
        #if os(iOS)
        Task {   // replaces its own pings only; task reminders are scheduled ahead too
        center.removePendingNotificationRequests(withIdentifiers: await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("checkin-") })
        guard Self.on, !Focus.shared.active else { return }
        register()
        for s in slots(after: Date(), limit: 30) {
            try? await center.add(UNNotificationRequest(identifier: "checkin-\(Int(s.timeIntervalSince1970))", content: content(s),
                trigger: UNCalendarNotificationTrigger(dateMatching: Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: s), repeats: false)))
        }
        }
        #endif
    }
    /// Mac, once a minute. Focus sessions already log themselves, so they aren't interrupted; after sleep only the latest slot pings.
    func tick() {
        guard Self.on, !Focus.shared.active else { lastSlot = Date(); return }
        guard let s = slots(after: lastSlot, limit: 200).last(where: { $0 <= Date() }) else { return }
        lastSlot = Date()
        guard Date().timeIntervalSince(s) < Double(Self.minutes) * 60 else { return }
        register()
        center.add(UNNotificationRequest(identifier: "checkin", content: content(s), trigger: nil))   // same id: replaces an unanswered ping
    }
    private func content(_ end: Date) -> UNMutableNotificationContent {
        let c = UNMutableNotificationContent()
        c.title = L("What did you just do?")
        c.body = "\(end.addingTimeInterval(-Double(Self.minutes) * 60).clock) – \(end.clock)"
        c.sound = .default; c.categoryIdentifier = Self.category; c.threadIdentifier = Self.category
        c.userInfo = ["end": end.timeIntervalSince1970, "minutes": Self.minutes]
        return c
    }
    /// The notification's own menu picks what the answer counts to, then takes the text.
    private func register() {
        let goals = Store.shared.goals.prefix(9).map { ($0.id.uuidString, $0.title) }
        let actions = ([("none", "Nothing important")] + goals).map {
            UNTextInputNotificationAction(identifier: $0.0, title: $0.1, options: [], textInputButtonTitle: "Log", textInputPlaceholder: "What did you do?")
        }
        center.setNotificationCategories([UNNotificationCategory(identifier: Self.category, actions: actions, intentIdentifiers: [])])
    }

    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification, withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([Self.category, Reminders.category].contains(n.request.content.categoryIdentifier) ? [.banner, .list, .sound] : [])
    }
    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse, withCompletionHandler done: @escaping () -> Void) {
        let n = r.notification.request.content, text = (r as? UNTextInputNotificationResponse)?.userText, action = r.actionIdentifier
        if n.categoryIdentifier == Reminders.category, let id = n.userInfo["task"] as? String {
            Task { @MainActor in Reminders.stop(id); Nav.shared.page = .tasks; done() }; return
        }
        guard n.categoryIdentifier == Self.category, let end = n.userInfo["end"] as? Double, let m = n.userInfo["minutes"] as? Int else { done(); return }
        Task { @MainActor in
            defer { done() }
            let slot = CheckIn(start: Date(timeIntervalSince1970: end - Double(m) * 60), seconds: Double(m) * 60)
            if let text {
                await Sync.pull()   // a background launch may hold an old copy; don't push it over newer edits
                var x = slot; x.title = text; x.goalID = UUID(uuidString: action)
                Store.shared.log(x); Store.shared.saveNow(); self.refresh()
                await Sync.push()
            } else if action == UNNotificationDefaultActionIdentifier {
                #if os(macOS)
                if let u = URL(string: "bearing://today") { NSWorkspace.shared.open(u) }   // reopens the window if it was closed
                #endif
                Nav.shared.checkIn = slot
            }
        }
    }
}

extension Store {
    /// Adds or edits a check-in. A new one starts after whatever is already logged in its stretch, and joins the previous one when it's the same thing.
    func log(_ c: CheckIn) {
        var c = c; c.title = c.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !c.title.isEmpty else { return }
        var l = data.checkIns ?? []
        if let i = l.firstIndex(where: { $0.id == c.id }) { l[i] = c; data.checkIns = l; return }
        let taken = (l.map { ($0.start, $0.end) } + data.sessions.map { ($0.start, $0.start.addingTimeInterval($0.seconds)) })
            .filter { $0.0 <= c.start && $0.1 > c.start && $0.1 < c.end }.map(\.1).max()
        if let taken { c.seconds = c.end.timeIntervalSince(taken); c.start = taken }
        if let i = l.firstIndex(where: { $0.title == c.title && $0.goalID == c.goalID && abs($0.end.timeIntervalSince(c.start)) < 60 }) { l[i].seconds = c.end.timeIntervalSince(l[i].start) }
        else { l.append(c) }
        data.checkIns = l
    }
}

/// Answers a ping, or edits an answer from the Actual column.
struct CheckInForm: View {
    @State var item: CheckIn
    @State private var store = Store.shared
    @Environment(\.dismiss) private var dismiss
    @FocusState private var typing: Bool
    private var saved: Bool { store.data.checkIns?.contains { $0.id == item.id } == true }
    private var blank: Bool { item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("What did you do?").font(.heading)
                Text("\(item.start.clock) to \(item.end.clock)").font(.app(.callout)).foregroundStyle(.secondary).monospacedDigit()
            }
            TextField("Answered email, read chapter 3…", text: $item.title).field().focused($typing).onSubmit(save)
            Dropdown("Counts to", selection: $item.goalID, options: [Opt("Nothing important", UUID?.none)] + store.goals.map { Opt($0.title, $0.id, goalColor($0.color)) })
            HStack {
                if saved { Button("Delete", role: .destructive) { store.data.checkIns?.removeAll { $0.id == item.id }; dismiss() } }
                Spacer()
                Button(saved ? "Cancel" : "Skip") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(saved ? "Save" : "Log", action: save).buttonStyle(PillButton()).keyboardShortcut(.defaultAction).disabled(blank)
            }
        }
        .padding(24)
        #if os(macOS)
        .frame(width: 400)
        #else
        .presentationDetents([.medium])
        #endif
        .onAppear { typing = true }
    }
    private func save() { guard !blank else { return }; store.log(item); dismiss() }
}

struct CheckInSettings: View {
    @AppStorage("checkin.on") private var on = false
    @AppStorage("checkin.minutes") private var minutes = 15
    @State private var denied = false
    @State private var store = Store.shared
    var body: some View {
        let p = store.data.prefs
        Section {
            Toggle("Ask what I've been doing", isOn: $on)
            if on { Stepper("Every \(minutes) min", value: $minutes, in: 5...60, step: 5) }
            if on && denied { Text("Notifications are off for Bearing. Turn them on in your system settings to get check-ins.").font(.app(.caption)).foregroundStyle(.red) }
        } header: { Text("Check-ins") } footer: {
            Text("A notification asks what you did and what it counts to, between \(p.dayStart ?? 9):00 and \(p.dayEnd ?? 19):00, except during focus sessions. Answers appear under Actual in the Day view. This setting is for this device only.")
                .font(.app(.caption)).foregroundStyle(.secondary)
        }
        .onChange(of: "\(on)\(minutes)\(p.dayStart ?? 9)\(p.dayEnd ?? 19)") { CheckIns.shared.refresh(); Task { await ask() } }
        .task { await ask() }
    }
    private func ask() async {
        guard on, !Store.isTesting else { return }
        denied = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) != true
    }
}
