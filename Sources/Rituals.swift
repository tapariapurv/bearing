import SwiftUI

// One Thing, five-minute starts, the weekly review and the life check. Plain strings, so the web app reads the same data.

struct OneThing: Codable, Hashable { var day: String; var title: String; var taskID: UUID?; var blockID: UUID?; var done: Bool? }
struct WeekReview: Codable, Identifiable, Hashable { var id: String; var wins: [String]; var improve: [String]; var top: [String] }   // id = day key it was written
struct LifeCheck: Codable, Identifiable, Hashable {
    var id: String; var scores: [String: Int]
    static let areas = ["Work", "Money", "Learning", "Body", "Mind", "Rest", "Partner", "Family", "Friends", "Joy"]
    /// The two or three areas asking for attention.
    var lowest: [String] { Self.areas.filter { scores[$0] != nil }.sorted { scores[$0]! < scores[$1]! }.prefix(3).filter { scores[$0]! < 8 } }
}

extension Store {
    var oneThing: OneThing? { data.oneThing.flatMap { $0.day == Date().dayKey ? $0 : nil } }
    var lastReview: WeekReview? { data.weekReviews?.max { $0.id < $1.id } }
    var lastLifeCheck: LifeCheck? { data.lifeChecks?.max { $0.id < $1.id } }
    var reviewDue: Bool { (lastReview?.id ?? "") <= Date().adding(days: -7).dayKey }

    /// Picks today's one thing: finds or adds the task, and holds an hour for it today if one is free.
    @discardableResult func setOneThing(_ raw: String) -> OneThing? {
        let title = raw.trimmingCharacters(in: .whitespacesAndNewlines); guard !title.isEmpty else { return nil }
        if let old = oneThing {
            if old.title == title { return old }
            if let b = data.blocks.first(where: { $0.id == old.blockID }), b.start > Date() { deleteBlock(b) }
        }
        if !data.tasks.contains(where: { !$0.done && $0.title.lowercased() == title.lowercased() }) { addTask(title, due: Date().startOfDay) }
        let t = data.tasks.first { !$0.done && $0.title.lowercased() == title.lowercased() }
        var one = OneThing(day: Date().dayKey, title: title, taskID: t?.id)
        if let b = data.blocks.first(where: { $0.taskID == t?.id && t != nil && $0.end > Date() && Calendar.current.isDateInToday($0.start) }) { one.blockID = b.id }
        else {
            let s = nextFreeSlot()
            if Calendar.current.isDateInToday(s) { one.blockID = addBlock(Block(title: title, start: s, end: s.addingTimeInterval(Double(data.prefs.blockLength) * 60), goalID: t?.goalID, taskID: t?.id)).id }
        }
        data.oneThing = one; return one
    }
    func finishOneThing(_ done: Bool = true) {
        guard var one = oneThing else { return }
        one.done = done; data.oneThing = one
        if let t = task(one.taskID), t.done != done { toggleDone(t) }
    }
    /// Saves the review and holds time for the top three, one a day from tomorrow.
    func saveReview(wins: [String], improve: [String], top: [String], schedule: Bool) {
        func clean(_ l: [String]) -> [String] { l.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty } }
        let r = WeekReview(id: Date().dayKey, wins: clean(wins), improve: clean(improve), top: Array(clean(top).prefix(3)))
        let before = data.weekReviews?.first { $0.id == r.id }?.top ?? []
        data.weekReviews = (data.weekReviews ?? []).filter { $0.id != r.id } + [r]
        guard schedule else { return }
        for (i, t) in r.top.enumerated() where !before.contains(t) {
            let day = Date().startOfDay.adding(days: i + 1), s = nextFreeSlot(from: day)
            let old = data.tasks.first { !$0.done && $0.title.lowercased() == t.lowercased() }
            if old == nil { addTask(t, due: day) }
            let k = old ?? data.tasks.first { !$0.done && $0.title == t }
            addBlock(Block(title: t, start: s, end: s.addingTimeInterval(Double(data.prefs.blockLength) * 60), goalID: k?.goalID, taskID: k?.id))
        }
    }
    func saveLifeCheck(_ scores: [String: Int]) {
        let key = Date().dayKey, old = data.lifeChecks?.first { $0.id == key }?.scores ?? [:]
        let new = scores.filter { LifeCheck.areas.contains($0.key) }.mapValues { min(10, max(0, $0)) }
        data.lifeChecks = (data.lifeChecks ?? []).filter { $0.id != key } + [LifeCheck(id: key, scores: old.merging(new) { $1 })]
    }
    /// What the coach and agents should know about all of this.
    var ritualContext: String {
        var o = ""
        if let x = oneThing { o += "Today's one thing: \(x.title)\(x.done == true ? " (done)" : "")\n" }
        if let r = lastReview { o += "Last weekly review (\(r.id)). Wins: \(r.wins.joined(separator: "; ")). To improve: \(r.improve.joined(separator: "; ")). Top priorities: \(r.top.joined(separator: "; "))\n" }
        if let c = lastLifeCheck { o += "Life check (\(c.id), 0 to 10): " + LifeCheck.areas.compactMap { a in c.scores[a].map { "\(a) \($0)" } }.joined(separator: ", ") + "\n" }
        return o
    }
}

/// Today's one thing: ask, then show it with a way to start.
struct OneThingCard: View {
    @State private var store = Store.shared
    @State private var focus = Focus.shared
    @State private var text = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let one = store.oneThing {
                let t = store.task(one.taskID), done = one.done == true || t?.done == true
                Text("Today's one thing").font(.app(.caption).weight(.medium)).foregroundStyle(.secondary)
                Button { store.finishOneThing(!done) } label: {
                    Label { Text(one.title).strikethrough(done).multilineTextAlignment(.leading) } icon: { Image(systemName: done ? "checkmark.circle.fill" : "circle").foregroundStyle(Color.brand) }.font(.app(.headline))
                }.buttonStyle(.plain).accessibilityValue(done ? "Done" : "Not done")
                if let b = store.data.blocks.first(where: { $0.id == one.blockID }) { Text("\(b.start.clock) to \(b.end.clock)").font(.app(.caption)).foregroundStyle(.secondary) }
                HStack {
                    if !done && !focus.active { Button("Start With 5 Minutes") { focus.begin(title: one.title, goal: t?.goalID, task: one.taskID, minutes: 5, warmUp: true) }.hint("Just five minutes. The timer keeps counting if you carry on.") }
                    Button("Change") { text = one.title; store.data.oneThing = nil }.buttonStyle(.plain).foregroundStyle(.secondary)
                }.font(.app(.callout))
            } else {
                Text("What one thing would make today count?").font(.app(.callout).weight(.medium))
                HStack {
                    TextField("Pick or type it", text: $text).field().onSubmit(set)
                    let open = store.data.tasks.filter { !$0.done }.sorted { ($0.due ?? .distantFuture, -$0.priority) < ($1.due ?? .distantFuture, -$1.priority) }.prefix(8)
                    if text.isEmpty && !open.isEmpty {
                        Menu { ForEach(Array(open)) { t in Button(t.title) { store.setOneThing(t.title) } } } label: { Image(systemName: "list.bullet") }.fixedSize().accessibilityLabel("Pick a task")
                    } else { Button("Set", action: set).disabled(text.isEmpty) }
                }
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading).surface(12)
    }
    private func set() { store.setOneThing(text); text = "" }
}

/// Shared frame for the two sheets.
private struct Ritual<Content: View>: View {
    let title: String, sub: String, save: String, act: () -> Void
    var back: (() -> Void)?
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L(title)).font(.heading); Text(L(sub)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ScrollView { content.frame(maxWidth: .infinity, alignment: .leading).padding(2) }
            HStack {
                Button(back == nil ? "Cancel" : "Back") { if let back { back() } else { dismiss() } }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(L(save), action: act).buttonStyle(PillButton()).controlSize(.large).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        #if os(macOS)
        .frame(width: 620, height: 620)
        #endif
    }
}

struct WeekReviewView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var store = Store.shared
    @State private var step = 0
    @State private var wins = ["", ""]
    @State private var improve = [""]
    @State private var top = ["", "", ""]
    @State private var schedule = true
    private static let titles = [("How did your week go?", "Start with what went well. Aim for two wins for every thing to improve."),
                                 ("Are your goals on track?", "Be honest. You can change this any time."), ("Pick your top three", "The three things that matter most in the next week.")]
    var body: some View {
        Ritual(title: Self.titles[step].0, sub: Self.titles[step].1, save: step == 2 ? "Save Review" : "Continue", act: next, back: step > 0 ? { step -= 1 } : nil) {
            VStack(alignment: .leading, spacing: 12) {
                if step == 0 {
                    let since = Date().adding(days: -7), done = store.data.tasks.filter { ($0.doneAt ?? .distantPast) > since }
                    Text("\(hm(store.data.sessions.filter { $0.start > since }.reduce(0) { $0 + $1.seconds })) focused, \(done.count) tasks done").font(.app(.headline))
                    if !done.isEmpty { Text(done.prefix(6).map(\.title).joined(separator: " · ")).font(.app(.caption)).foregroundStyle(.secondary) }
                    lines("Wins", $wins, "Something that went well")
                    lines("To improve", $improve, "Something to do differently")
                } else if step == 1 {
                    if store.goals.isEmpty { Text("No goals yet. Add some on the Goals page.").foregroundStyle(.secondary) }
                    ForEach(store.goals) { g in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack { GoalIcon(goal: g); Text(g.title).font(.app(.headline)) }
                            Picker("Status", selection: Binding(get: { g.status }, set: { v in if let i = store.data.goals.firstIndex(where: { $0.id == g.id }) { store.data.goals[i].status = v } })) {
                                Text("On track").tag(GoalStatus.onTrack); Text("Adjust").tag(GoalStatus.adjust); Text("Off track").tag(GoalStatus.offTrack)
                            }.pickerStyle(.segmented).labelsHidden()
                        }.padding(12).surface(12)
                    }
                } else {
                    ForEach(0..<3, id: \.self) { i in TextField("Priority \(i + 1)", text: $top[i]).field() }
                    Toggle("Hold time for each on my calendar", isOn: $schedule)
                }
            }
        }
        .onAppear { if let r = store.lastReview, r.id == Date().dayKey { wins = r.wins + [""]; improve = r.improve + [""]; top = (r.top + ["", "", ""]).prefix(3).map { $0 } } }
    }
    private func lines(_ t: String, _ l: Binding<[String]>, _ hint: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L(t)).font(.app(.callout).weight(.semibold))
            ForEach(l.wrappedValue.indices, id: \.self) { i in TextField(L(hint), text: l[i]).field() }
            Button("Add Another") { l.wrappedValue.append("") }.font(.app(.callout))
        }
    }
    private func next() { if step < 2 { step += 1 } else { store.saveReview(wins: wins, improve: improve, top: top, schedule: schedule); dismiss() } }
}

struct LifeCheckView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var store = Store.shared
    @State private var scores: [String: Int] = [:]
    var body: some View {
        Ritual(title: "Life check", sub: "How satisfied are you with each area, from 0 to 10? The lowest ones are worth a little attention next.", save: "Save", act: { store.saveLifeCheck(scores); dismiss() }) {
            VStack(spacing: 10) {
                LifeWheel(now: scores, before: store.data.lifeChecks?.filter { $0.id < Date().dayKey }.max { $0.id < $1.id }?.scores).frame(height: 230)
                ForEach(LifeCheck.areas, id: \.self) { a in
                    HStack {
                        Text(L(a)).frame(width: 74, alignment: .leading)
                        Slider(value: Binding(get: { Double(scores[a] ?? 5) }, set: { scores[a] = Int($0.rounded()) }), in: 0...10).accessibilityLabel(L(a)).accessibilityValue("\(scores[a] ?? 5) out of 10")
                        Text("\(scores[a] ?? 5)").monospacedDigit().frame(width: 24, alignment: .trailing)
                    }
                }
                let low = LifeCheck(id: "", scores: scores).lowest
                if !low.isEmpty { Text("Needs attention: \(low.joined(separator: ", "))").font(.app(.callout)).foregroundStyle(.secondary) }
            }
        }
        .onAppear { for a in LifeCheck.areas { scores[a] = store.lastLifeCheck?.scores[a] ?? 5 } }
    }
}
/// The wheel: this check filled in, the previous one as an outline.
struct LifeWheel: View {
    let now: [String: Int], before: [String: Int]?
    var body: some View {
        Canvas { c, size in
            let n = LifeCheck.areas.count, mid = CGPoint(x: size.width / 2, y: size.height / 2), r = min(size.width, size.height) / 2 - 22
            func at(_ i: Int, _ v: Double) -> CGPoint { let a = Double(i) / Double(n) * 2 * .pi - .pi / 2; return CGPoint(x: mid.x + cos(a) * r * v, y: mid.y + sin(a) * r * v) }
            func shape(_ v: (Int) -> Double) -> Path { var p = Path(); p.addLines((0..<n).map { at($0, v($0)) }); p.closeSubpath(); return p }
            for k in [0.25, 0.5, 0.75, 1] { c.stroke(shape { _ in k }, with: .color(.primary.opacity(0.1))) }
            if let before { c.stroke(shape { Double(before[LifeCheck.areas[$0]] ?? 0) / 10 }, with: .color(.secondary), style: .init(lineWidth: 1.5, dash: [4, 3])) }
            let p = shape { Double(now[LifeCheck.areas[$0]] ?? 0) / 10 }
            c.fill(p, with: .color(.brand.opacity(0.25))); c.stroke(p, with: .color(.brand), lineWidth: 2)
            for (i, a) in LifeCheck.areas.enumerated() { c.draw(Text(L(a)).font(.caption2).foregroundStyle(.secondary), at: at(i, 1.14)) }
        }.accessibilityHidden(true)
    }
}
