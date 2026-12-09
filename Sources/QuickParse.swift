import SwiftUI

/// What a typed task says beyond its title, Todoist-style:
/// "Draft 1 by next Tue 5pm for MakerWorks Lab p1" → title "Draft 1", due, class, priority.
struct TaskParse {
    enum Kind { case date, place, priority, repeats }
    struct Token: Hashable { var kind: Kind; var label: String; var tint: Color? = nil }
    var title: String
    var due: Date?
    var every: String?          // Todoist phrase, e.g. "every monday at 9am"
    var priority: Int?          // Todoist scale: 4 is P1
    var area: UUID?, goal: UUID?, sub: String?
    var tokens: [Token] = []

    private static let weekdays = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]
    private static let dayWord = #"mon(?:day)?|tue(?:s(?:day)?)?|wed(?:nesday)?|thu(?:rs(?:day)?)?|fri(?:day)?|sat(?:urday)?|sun(?:day)?"#
    private static let time = #"(?:noon|midnight|\d{1,2}(?::\d{2})?\s*(?:am|pm)|\d{1,2}:\d{2})"#

    static func parse(_ raw: String, now: Date = Date(), areas: [Area], goals: [Goal]) -> TaskParse {
        let s = raw as NSString, cal = Calendar.current, today = now.startOfDay
        var p = TaskParse(title: raw), cuts: [NSRange] = []
        func free(_ r: NSRange) -> Bool { !cuts.contains { NSIntersectionRange($0, r).length > 0 } }
        func find(_ pattern: String, in text: String = raw) -> [NSTextCheckingResult] {
            (try? NSRegularExpression(pattern: pattern, options: .caseInsensitive))?.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length)) ?? []
        }
        func sub(_ m: NSTextCheckingResult, _ i: Int) -> String? { m.range(at: i).location == NSNotFound ? nil : s.substring(with: m.range(at: i)) }
        /// Swallow a connector right before a match: "by", "due", "on", and "buy" (how dictation hears "by").
        func widen(_ r: NSRange, _ words: String) -> NSRange {
            let head = s.substring(to: r.location)
            guard let m = find(#"(?:^|\s)(?:"# + words + #")\s+$"#, in: head).last else { return r }
            let start = m.range.location + (head as NSString).substring(with: m.range).prefix { $0 == " " }.utf16.count
            // Keep "buy" when it is the whole title ("buy tomorrow").
            if s.substring(with: NSRange(location: start, length: 3)).lowercased() == "buy", s.substring(to: start).trimmingCharacters(in: .whitespaces).isEmpty { return r }
            return NSRange(location: start, length: NSMaxRange(r) - start)
        }
        func clock(_ t: String?, on day: Date) -> Date {
            guard let t = t?.lowercased().replacingOccurrences(of: " ", with: "") else { return day }
            if t == "noon" { return day.addingTimeInterval(12 * 3600) }
            if t == "midnight" { return day }
            let digits = t.filter { $0.isNumber || $0 == ":" }.split(separator: ":")
            var h = Int(digits.first ?? "") ?? 9; let m = digits.count > 1 ? Int(digits[1]) ?? 0 : 0
            if t.hasSuffix("pm"), h < 12 { h += 12 }; if t.hasSuffix("am"), h == 12 { h = 0 }
            return cal.date(bySettingHour: min(h, 23), minute: min(m, 59), second: 0, of: day) ?? day
        }

        // Priority: p1–p4, !!!, !!, urgent
        if let m = find(#"(?<!\S)(p[1-4]|!{2,3})(?!\S)|\burgent\b"#).first {
            let t = s.substring(with: m.range).lowercased()
            let v = t.hasPrefix("p") ? 5 - Int(String(t.last!))! : t == "!!" ? 3 : 4
            p.priority = v; cuts.append(m.range); p.tokens.append(Token(kind: .priority, label: "P\(5 - v)"))
        }

        // Repeats: "every monday at 9am", "every 2 weeks", "daily"
        let rep = #"\bevery\s+(?:other\s+)?(?:day|weekday|week|month|year|\d+\s+(?:days|weeks|months)|"# + dayWord + #")\b|\b(?:daily|weekly|monthly|yearly)\b"#
        if let m = find("(?:" + rep + #")(?:\s+at\s+("# + time + #"))?"#).first(where: { free($0.range) }) {
            var phrase = s.substring(with: m.range).lowercased()
            for (a, b) in ["daily": "every day", "weekly": "every week", "monthly": "every month", "yearly": "every year"] where phrase.hasPrefix(a) { phrase = b + phrase.dropFirst(a.count) }
            p.every = phrase; cuts.append(m.range)
            p.due = clock(sub(m, 1), on: next(phrase, onOrAfter: today))
            p.tokens.append(Token(kind: .repeats, label: phrase.prefix(1).uppercased() + phrase.dropFirst()))
        }

        // Class, project, goal or sub-project: "#MakerWorks", "for MakerWorks Lab", "in Biology / Lab 4"
        struct Place { var key: String, label: String, area: UUID?, goal: UUID?, sub: String?, tint: Color }
        func norm(_ x: String) -> String { x.lowercased().filter { $0.isLetter || $0.isNumber } }
        var places: [Place] = []
        for a in areas where a.active {
            places.append(Place(key: norm(a.name), label: a.name, area: a.id, goal: nil, sub: nil, tint: a.tint))
            for x in a.subs ?? [] {
                places.append(Place(key: norm(a.name + x), label: "\(a.name) › \(x)", area: a.id, goal: nil, sub: x, tint: a.tint))
                places.append(Place(key: norm(x), label: "\(a.name) › \(x)", area: a.id, goal: nil, sub: x, tint: a.tint))
            }
        }
        for g in goals { places.append(Place(key: norm(g.title), label: g.title, area: nil, goal: g.id, sub: nil, tint: goalColor(g.color))) }
        func best(_ span: String) -> Place? {
            let k = norm(span); guard !k.isEmpty else { return nil }
            if let e = places.first(where: { $0.key == k }) { return e }
            let pre = places.filter { k.count >= 5 && k.count * 2 >= $0.key.count && $0.key.hasPrefix(k) }
            let short = pre.filter { $0.key.count == pre.map(\.key.count).min() }
            return Set(short.map(\.label)).count == 1 ? short.first : nil
        }
        placing: for m in find(#"(?:(?<=\s)|^)(?:#|(?:for|in)\s+)(?=\S)"#) where free(m.range) {
            let words = find(#"[^\s,.;]+"#, in: s.substring(from: NSMaxRange(m.range))).prefix(6)
            for n in stride(from: words.count, through: 1, by: -1) {
                let end = NSMaxRange(m.range) + NSMaxRange(words[words.startIndex + n - 1].range)
                let r = NSRange(location: m.range.location, length: end - m.range.location)
                guard free(r), let hit = best(s.substring(with: NSRange(location: NSMaxRange(m.range), length: end - NSMaxRange(m.range)))) else { continue }
                p.area = hit.area; p.goal = hit.goal; p.sub = hit.sub
                cuts.append(widen(r, "buy")); p.tokens.append(Token(kind: .place, label: hit.label, tint: hit.tint))
                break placing
            }
        }

        // Dates: a few phrasings the system detector misses, then the detector itself.
        if p.every == nil {
            let rules: [(String, (NSTextCheckingResult) -> Date?)] = [
                (#"\b(?:eod|end of (?:the )?day)\b"#, { _ in today }),
                (#"\b(?:eow|end of (?:the )?week)\b"#, { _ in next("every fri", onOrAfter: today) }),
                (#"\b(?:this )?weekend\b"#, { _ in next("every sat", onOrAfter: today) }),
                (#"\bnext week\b"#, { _ in next("every mon", onOrAfter: today.adding(days: 1)) }),
                (#"\b(?:eom|end of (?:the )?month)\b"#, { _ in cal.dateInterval(of: .month, for: now).map { $0.end.adding(days: -1).startOfDay } }),
                (#"\bnext month\b"#, { _ in cal.dateInterval(of: .month, for: now).map { $0.end } }),
                (#"\b(?:on )?the (\d{1,2})(?:st|nd|rd|th)\b"#, { m in
                    guard let d = Int(s.substring(with: m.range(at: 1))), (1...31).contains(d) else { return nil }
                    var c = cal.dateComponents([.year, .month], from: now); c.day = d
                    guard let x = cal.date(from: c) else { return nil }
                    return x < today ? cal.date(byAdding: .month, value: 1, to: x) : x
                }),
            ]
            var hit: (NSRange, Date)?
            for (pattern, date) in rules {
                if let m = find(pattern).first(where: { free($0.range) }), let d = date(m) { hit = (m.range, d); break }
            }
            if hit == nil {
                // Blank out what is already used, and connectors the detector misreads ("due Dec 12").
                var masked = raw
                for r in cuts { masked = (masked as NSString).replacingCharacters(in: r, with: String(repeating: " ", count: r.length)) }
                for m in find(#"\b(?:due|by|before|until)\b"#, in: masked) { masked = (masked as NSString).replacingCharacters(in: m.range, with: String(repeating: " ", count: m.range.length)) }
                if let m = (try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue))?
                    .matches(in: masked, range: NSRange(location: 0, length: (masked as NSString).length)).first(where: { $0.date != nil && free($0.range) }), let d = m.date {
                    let text = s.substring(with: m.range)
                    let timed = !find(#"\d\s*(?:am|pm)\b|\d:\d\d|\bnoon\b|\bmidnight\b|\btonight\b|\bmorning\b|\bafternoon\b|\bevening\b"#, in: text).isEmpty
                    hit = (m.range, timed ? d : d.startOfDay)
                }
            }
            if let (r, d) = hit {
                p.due = d; cuts.append(widen(r, "due|by|before|until|on|buy"))
                p.tokens.insert(Token(kind: .date, label: Self.label(d)), at: 0)
            }
        }

        var t = raw as NSString
        for r in cuts.sorted(by: { $0.location > $1.location }) { t = t.replacingCharacters(in: r, with: " ") as NSString }
        let title = (t as String).split(whereSeparator: \.isWhitespace).joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " ,;:-–—"))
        p.title = title.isEmpty ? raw.trimmingCharacters(in: .whitespaces) : title
        return p
    }

    /// The first day on or after `day` that a Todoist "every …" phrase lands on.
    static func next(_ every: String, onOrAfter day: Date) -> Date {
        let cal = Calendar.current, e = every.lowercased(), day = day.startOfDay
        if let i = weekday(in: e) {
            let wd = cal.component(.weekday, from: day) - 1
            return day.adding(days: (i - wd + 7) % 7)
        }
        if e.contains("weekday") { var d = day; while cal.isDateInWeekend(d) { d = d.adding(days: 1) }; return d }
        return day
    }
    private static func weekday(in e: String) -> Int? {
        let words = e.split(separator: " ").filter { !$0.hasPrefix("month") }
        return weekdays.firstIndex { w in words.contains { $0.hasPrefix(w) } }
    }
    /// The next due date after a recurring task is checked off.
    static func advance(_ every: String, from due: Date) -> Date {
        let cal = Calendar.current, e = every.lowercased(), d = due.startOfDay
        let n = Int(e.split(separator: " ").first { Int($0) != nil } ?? "") ?? (e.contains("other") ? 2 : 1)
        let step: Date
        if e.contains("weekday") { return next(e, onOrAfter: d.adding(days: 1)).addingTimeInterval(due.timeIntervalSince(d)) }
        else if weekday(in: e) != nil || e.contains("week") { step = d.adding(days: 7 * n) }
        else if e.contains("month") { step = cal.date(byAdding: .month, value: n, to: d) ?? d.adding(days: 30) }
        else if e.contains("year") { step = cal.date(byAdding: .year, value: n, to: d) ?? d.adding(days: 365) }
        else { step = d.adding(days: n) }
        return step.addingTimeInterval(due.timeIntervalSince(d))
    }
    static func label(_ d: Date) -> String {
        let cal = Calendar.current
        let day = cal.isDateInToday(d) ? "Today" : cal.isDateInTomorrow(d) ? "Tomorrow"
            : d.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        return d == d.startOfDay ? day : "\(day) \(d.formatted(date: .omitted, time: .shortened))"
    }
}

extension Store {
    /// A task typed by hand: what the text says wins over where it was typed.
    func addTyped(_ raw: String, goal: UUID? = nil, area: UUID? = nil, sub: String? = nil, due: Date? = nil) {
        let p = TaskParse.parse(raw, areas: data.areas ?? [], goals: goals)
        let placed = p.area != nil || p.goal != nil
        addTask(p.title, goal: placed ? p.goal : goal, area: placed ? p.area : area, sub: placed ? p.sub : sub, due: p.due ?? due, every: p.every, priority: p.priority)
    }
}

/// Shows under an Add-a-task field what the text was understood to mean. Instant: it changes on every keystroke.
struct ParseHint: View {
    let text: String
    @State private var store = Store.shared
    var body: some View {
        let p = TaskParse.parse(text, areas: store.data.areas ?? [], goals: store.goals)
        if !p.tokens.isEmpty {
            HStack(spacing: 6) {
                ForEach(p.tokens, id: \.self) { t in
                    let icon = switch t.kind { case .date: "calendar"; case .place: "folder"; case .priority: "flag.fill"; case .repeats: "repeat" }
                    let c = t.tint ?? (t.kind == .priority ? .red : Color.brand)
                    Label(t.label, systemImage: icon).font(.app(.caption).weight(.medium)).lineLimit(1)
                        .padding(.horizontal, 7).padding(.vertical, 3).background(c.opacity(0.14), in: .capsule).foregroundStyle(c)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
