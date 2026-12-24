import SwiftUI
import UserNotifications
import CoreLocation

// Scheduling, smart filters, estimates and reminders. web/core.js has the same rules for the web app; change both together.

extension TaskItem {
    /// Smart filter: every word must match. #tag  p1–p4  today  overdue  week  nodate  <30m  plain text.
    func matches(_ q: String, now: Date = Date()) -> Bool {
        let today = now.startOfDay, day = due?.startOfDay
        return q.lowercased().split(separator: " ").allSatisfy { w in
            if w.hasPrefix("#") { return (tags ?? []).contains { $0.lowercased() == w.dropFirst() } }
            switch w {
            case "p1", "p2", "p3", "p4": return priority == 5 - Int(w.dropFirst())!
            case "today": return day == today
            case "overdue": return day.map { $0 < today } ?? false
            case "week": return day.map { $0 >= today && $0 <= today.adding(days: 6) } ?? false
            case "nodate": return due == nil
            default:
                if w.hasPrefix("<"), w.hasSuffix("m"), let m = Int(w.dropFirst().dropLast()) { return (estimate ?? 0) > 0 && estimate! < m }
                return (title + " " + notes).lowercased().contains(w)
            }
        }
    }
    /// Eisenhower square: 0 do first, 1 schedule, 2 delegate, 3 drop. Important is P1 or P2; urgent is due by tomorrow.
    var quadrant: Int { (priority >= 3 ? 0 : 2) + (urgent ? 0 : 1) }
    var urgent: Bool { due.map { $0 < Date().startOfDay.adding(days: 2) } ?? false }
}
extension Habit {
    /// Days in a row, up to today (or yesterday if today isn't ticked yet).
    func streak(_ now: Date = Date()) -> Int {
        let has = Set(days); var d = now.startOfDay, n = 0
        if !has.contains(d.dayKey) { d = d.adding(days: -1) }
        while has.contains(d.dayKey) { n += 1; d = d.adding(days: -1) }
        return n
    }
}

extension Store {
    // MARK: Undo
    /// Runs a schedule change as one undo step, then clears up clashes if that's switched on.
    func change(_ body: () -> Void) {
        guard !changing else { return body() }
        changing = true; defer { changing = false }
        let old = Dictionary(data.blocks.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        body()
        if data.prefs.autoMove == true { reflow() }
        let new = Dictionary(data.blocks.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let diff = Set(old.keys).union(new.keys).filter { old[$0] != new[$0] }.map { (id: $0, was: old[$0]) }
        if !diff.isEmpty { undos = undos.suffix(19) + [diff] }
    }
    /// Puts back only the blocks that step touched, so edits synced in since then stay.
    func undoSchedule() {
        guard let step = undos.popLast() else { return }
        changing = true; defer { changing = false }
        for (id, was) in step {
            let now = data.blocks.first { $0.id == id }
            switch (now, was) {
            case (let n?, nil): deleteBlock(n)
            case (nil, var w?): w.eventID = nil; addBlock(w)
            case (let n?, var w?): w.eventID = n.eventID; updateBlock(w)
            case (nil, nil): break
            }
        }
    }

    // MARK: Free time
    /// Open and close hours: the project's own, then that weekday's, then the usual ones. [0, 0] is a day off.
    func hours(_ day: Date, area: UUID? = nil) -> (Int, Int) {
        let own = data.areas?.first { $0.id == area && area != nil }?.hours ?? data.prefs.hours?[String(Calendar.current.component(.weekday, from: day) - 1)]
        return own.flatMap { $0.count == 2 ? ($0[0], $0[1]) : nil } ?? (data.prefs.dayStart ?? 9, data.prefs.dayEnd ?? 19)
    }
    /// Free stretches inside working hours, keeping `prefs.buffer` minutes around blocks and events. Events marked "free" don't count.
    func gaps(from: Date, area: UUID? = nil, days: Int = 14, blocks: [Block]? = nil) -> [DateInterval] {
        let cal = Calendar.current, first = from.startOfDay, buf = Double(data.prefs.buffer ?? 0) * 60
        let busy = ((blocks ?? data.blocks).map { ($0.start - buf, $0.end + buf) }
            + CalendarService.shared.events(from: first, to: first.adding(days: days)).filter { !$0.free }.map { ($0.start - buf, $0.end + buf) }).sorted { $0.0 < $1.0 }
        var out: [DateInterval] = []
        for i in 0..<days {
            let day = first.adding(days: i), (h0, h1) = hours(day, area: area)
            func at(_ h: Int) -> Date { h > 23 ? day.adding(days: 1) : cal.date(bySettingHour: h, minute: 0, second: 0, of: day) ?? day }
            let s = at(h0), e = at(h1); var t = max(s, Date(timeIntervalSince1970: (from.timeIntervalSince1970 / 900).rounded(.up) * 900))
            for (a, b) in busy where b > s && a < e { if a > t { out.append(DateInterval(start: t, end: min(a, e))) }; t = max(t, b) }
            if e > t { out.append(DateInterval(start: t, end: e)) }
        }
        return out
    }
    /// Books what is left of a task's planned time into the next free gaps, in pieces of at least 30 minutes.
    @discardableResult func split(_ t: TaskItem, from: Date = Date()) -> Int {
        var left = (t.estimate ?? data.prefs.blockLength) - Int(data.blocks.filter { $0.taskID == t.id && $0.end > from }.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) } / 60), n = 0
        let free = gaps(from: from, area: t.areaID)
        change {
            for g in free {
                if left <= 0 { break }
                let room = Int(g.duration / 60); if room < min(30, left) { continue }
                var m = min(room, left); if left - m > 0, left - m < 30, m >= 60 { m -= 30 }   // no crumbs at the end
                block(task: t, at: g.start, minutes: m); left -= m; n += 1
            }
        }
        return n
    }
    /// Moves today's later task blocks off whatever they clash with. `pull` also slides them earlier.
    func reflow(now: Date = Date(), pull: Bool = false) {
        let cal = Calendar.current, later = { (b: Block) in b.taskID != nil && b.start > now && cal.isDate(b.start, inSameDayAs: now) }
        let events = CalendarService.shared.events(from: now.startOfDay, to: now.startOfDay.adding(days: 1)).filter { !$0.free }
        var set = data.blocks.filter { !later($0) }, after = now
        for b in data.blocks.filter(later).sorted(by: { $0.start < $1.start }) {
            var b = b; let len = b.end.timeIntervalSince(b.start)
            let hit = set.contains { $0.start < b.end && $0.end > b.start } || events.contains { $0.start < b.end && $0.end > b.start }
            if hit || pull, let to = gaps(from: pull ? after : b.start, area: task(b.taskID)?.areaID, blocks: set).first(where: { $0.duration >= len })?.start,
               to != b.start, hit || (to < b.start && cal.isDate(to, inSameDayAs: now)) {
                b.start = to; b.end = to + len; updateBlock(b)
            }
            set.append(b); after = b.end
        }
    }
    /// A task finished before its block ended: close the block now and slide the rest of the day up.
    func finishEarly(_ t: TaskItem, now: Date = Date()) {
        guard var b = data.blocks.first(where: { $0.taskID == t.id && $0.start < now && $0.end > now }) else { return }
        change { b.end = now; updateBlock(b); reflow(now: now, pull: true) }
    }

    // MARK: Numbers
    /// Minutes planned for a day (blocks, plus planned time of tasks due with no block yet) against its limit.
    func workload(_ day: Date = Date()) -> (planned: Int, limit: Int) {
        let on = blocks(on: day), (a, b) = hours(day), cal = Calendar.current
        let due = data.tasks.filter { t in !t.done && t.due.map { cal.isDate($0, inSameDayAs: day) } == true && !on.contains { $0.taskID == t.id } }
        return (Int(on.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) } / 60) + due.reduce(0) { $0 + ($1.estimate ?? 0) }, data.prefs.capacity.flatMap { $0 > 0 ? $0 : nil } ?? (b - a) * 60)
    }
    /// Median minutes that similar finished tasks took (focus time, else planned time).
    func suggestMinutes(_ title: String, area: UUID?) -> Int? {
        func words(_ s: String) -> Set<Substring> { Set(s.lowercased().split { !$0.isLetter && !$0.isNumber }.filter { $0.count > 2 }.map { Substring(String($0)) }) }
        let w = words(title); var got: [(Double, Double)] = []
        for t in data.tasks where t.done {
            let hit = words(t.title).intersection(w).count; if hit == 0 { continue }
            let f = data.sessions.filter { $0.taskID == t.id }.reduce(0) { $0 + $1.seconds } / 60, m = f > 0 ? f : Double(t.estimate ?? 0)
            if m >= 1 { got.append((Double(hit) + (area != nil && t.areaID == area ? 0.5 : 0), m)) }
        }
        let m = got.sorted { $0.0 > $1.0 }.prefix(5).map(\.1).sorted()
        return m.isEmpty ? nil : max(5, Int((m[m.count / 2] / 5).rounded()) * 5)
    }
    /// Focus sessions as CSV. Text that a spreadsheet would run as a formula is quoted off.
    var timesheet: String {
        func c(_ s: String) -> String {
            let s = s.first.map { "=+-@\t\r".contains($0) } == true ? "'" + s : s
            return s.contains { ",\"\n\r".contains($0) } ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
        }
        let rows = data.sessions.sorted { $0.start < $1.start }.map { s in
            [s.start.dayKey, hhmm(s.start), String(Int((s.seconds / 60).rounded())), s.title, data.areas?.first { $0.id == task(s.taskID)?.areaID }?.name ?? "", goal(s.goalID)?.title ?? ""]
        }
        return ([["Date", "Start", "Minutes", "Title", "Class or project", "Goal"]] + rows).map { $0.map(c).joined(separator: ",") }.joined(separator: "\n")
    }
}

// MARK: - Task reminders

@MainActor enum Reminders {
    nonisolated static let category = "task-reminder"
    private static var stopped: [String: Date] = [:], last: [String]?
    /// What should ring from now on, soonest first. A ringing reminder repeats every minute for 15 minutes.
    static func due(_ tasks: [TaskItem], now: Date = Date()) -> [(id: String, at: Date, task: TaskItem)] {
        var out: [(id: String, at: Date, task: TaskItem)] = []
        for t in tasks where !t.done {
            for r in t.reminders ?? [] { for i in 0..<(t.nag == true ? 15 : 1) {
                let at = r + Double(i) * 60; if at <= now { continue }
                if i > 0, let s = stopped[t.id.uuidString], r <= s { continue }   // opened: no more repeats of that one
                out.append(("task-\(t.id.uuidString)-\(Int(at.timeIntervalSince1970))", at, t))
            } }
        }
        return Array(out.sorted { $0.at < $1.at }.prefix(30))   // iOS keeps 64 pending in all
    }
    static func stop(_ task: String) { stopped[task] = Date(); sync() }
    static func sync() {
        guard !Store.isTesting else { return }
        let want = due(Store.shared.data.tasks), places = Store.shared.data.tasks.filter { !$0.done && $0.place != nil }.prefix(10)
        let key = want.map { $0.id + $0.task.title } + places.map { "\($0.id)\($0.title)\($0.place!)" }
        guard key != last else { return }; last = key
        func content(_ t: TaskItem, _ body: String) -> UNMutableNotificationContent {
            let c = UNMutableNotificationContent(); c.title = t.title; c.body = body; c.sound = .default
            c.categoryIdentifier = category; c.threadIdentifier = t.id.uuidString; c.userInfo = ["task": t.id.uuidString]; return c
        }
        var reqs = want.map { w in
            UNNotificationRequest(identifier: w.id, content: content(w.task, w.task.due.map { String(localized: "Due \($0.formatted(.dateTime.weekday().month(.abbreviated).day()))") } ?? L("Task reminder")),
                trigger: UNCalendarNotificationTrigger(dateMatching: Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: w.at), repeats: false))
        }
        #if os(iOS)
        reqs += places.map { t in
            let r = CLCircularRegion(center: CLLocationCoordinate2D(latitude: t.place!.lat, longitude: t.place!.lon), radius: 150, identifier: t.id.uuidString); r.notifyOnExit = false
            return UNNotificationRequest(identifier: "task-place-\(t.id.uuidString)", content: content(t, "You're at \(t.place!.name)."), trigger: UNLocationNotificationTrigger(region: r, repeats: false))
        }
        #else
        Places.shared.watch(places.map { t in (t.id.uuidString, t.place!, content(t, "You're at \(t.place!.name).")) })
        #endif
        let c = UNUserNotificationCenter.current(), list = reqs
        Task {
            c.removePendingNotificationRequests(withIdentifiers: await c.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("task-") })
            for r in list { try? await c.add(r) }
        }
    }
}

/// Asks for the location. On the Mac it also watches the places itself, while Bearing is open: only iPhone notifications can wait for a place on their own.
@MainActor final class Places: NSObject {
    static let manager = CLLocationManager()
    #if os(macOS)
    static let shared = Places()
    private var notes: [String: UNNotificationContent] = [:], inside: Set<String> = []
    func watch(_ l: [(String, TaskPlace, UNNotificationContent)]) {
        let m = Self.manager; m.delegate = self
        notes = Dictionary(l.map { ($0.0, $0.2) }, uniquingKeysWith: { a, _ in a }); inside.formIntersection(notes.keys)
        for r in m.monitoredRegions { m.stopMonitoring(for: r) }
        for (id, p, _) in l { m.startMonitoring(for: CLCircularRegion(center: CLLocationCoordinate2D(latitude: p.lat, longitude: p.lon), radius: 150, identifier: id)) }
    }
    fileprivate func arrived(_ id: String) {
        guard let c = notes[id], inside.insert(id).inserted else { return }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "place-\(id)", content: c, trigger: nil))
    }
    #endif
}
#if os(macOS)
extension Places: CLLocationManagerDelegate {
    nonisolated func locationManager(_ m: CLLocationManager, didEnterRegion r: CLRegion) { let id = r.identifier; Task { @MainActor in arrived(id) } }
    nonisolated func locationManager(_ m: CLLocationManager, didExitRegion r: CLRegion) { let id = r.identifier; Task { @MainActor in inside.remove(id) } }
}
#endif
