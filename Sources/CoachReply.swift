import SwiftUI
import Charts

/// One piece of a coach reply, as web/app/coach.js reads it: heading, paragraph, bullet, numbered line or visual.
struct ReplyPart: Decodable { var k: String, text: String, n: Int?, v: Visual? }
struct Visual: Decodable {
    var type: String, title: String, unit: String, items: [Item]
    struct Item: Decodable {
        var label: String, note: String, number: Double?, words: String?, target: Double?, start: String?, end: String?
        enum Keys: String, CodingKey { case label, note, value, target, start, end }
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: Keys.self)
            label = try c.decode(String.self, forKey: .label); note = try c.decode(String.self, forKey: .note)
            number = try? c.decode(Double.self, forKey: .value); words = try? c.decode(String.self, forKey: .value)
            target = try? c.decode(Double.self, forKey: .target); start = try? c.decode(String.self, forKey: .start); end = try? c.decode(String.self, forKey: .end)
        }
    }
    func shown(_ x: Double) -> String { x.formatted(.number.precision(.fractionLength(0...1))) + (unit.count > 1 && unit.first!.isLetter ? " " : "") + unit }
}

/// A coach reply with its Markdown and visuals drawn. Copes with one that is still arriving.
struct CoachReply: View {
    let text: String
    var body: some View {
        let parts: [ReplyPart] = Script.now("coachParts", text) ?? []
        VStack(alignment: .leading, spacing: 9) {
            if parts.isEmpty { Text("…") }
            ForEach(parts.indices, id: \.self) { i in
                let p = parts[i]
                switch p.k {
                case "v": if let v = p.v { VisualView(v: v).padding(.vertical, 4) }
                case "h": Text(md(p.text)).font(.app(size: 15, weight: .semibold)).padding(.top, 4)
                case "li": row("•", p.text)
                case "ol": row("\(p.n ?? 1).", p.text)
                default: Text(md(p.text)).lineSpacing(3)
                }
            }
        }.textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
    }
    private func row(_ mark: String, _ s: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) { Text(mark).foregroundStyle(.secondary).monospacedDigit(); Text(md(s)).lineSpacing(3) }
    }
    private func md(_ s: String) -> AttributedString { (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s) }
}

struct VisualView: View {
    let v: Visual
    @State private var picked: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !v.title.isEmpty { Text(v.title).font(.app(.callout).weight(.semibold)) }
            switch v.type {
            case "stats": HStack(alignment: .top, spacing: 16) { each { i in
                VStack(alignment: .leading, spacing: 2) {
                    Text(i.label).font(.app(.caption)).foregroundStyle(.secondary)
                    Text(i.words ?? "").font(.app(size: 24, weight: .semibold)).minimumScaleFactor(0.6).lineLimit(1)
                    if !i.note.isEmpty { Text(i.note).font(.app(.caption)).foregroundStyle(.secondary) }
                }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
            } }
            case "bars": each(bar)
            case "line": line
            default: VStack(spacing: 6) { each { i in
                HStack(spacing: 12) {
                    Text(i.start! + (i.end.map { "–" + $0 } ?? "")).font(.app(.caption)).monospacedDigit().foregroundStyle(.secondary).frame(width: 82, alignment: .leading)
                    HStack(spacing: 10) {
                        Capsule().fill(Color.brand).frame(width: 4)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(i.label).font(.app(.callout).weight(.medium))
                            if !i.note.isEmpty { Text(i.note).font(.app(.caption)).foregroundStyle(.secondary) }
                        }.padding(.vertical, 7)
                        Spacer(minLength: 0)
                    }.fixedSize(horizontal: false, vertical: true).background(Color.primary.opacity(0.05)).clipShape(.rect(cornerRadius: 9))
                }.accessibilityElement(children: .combine)
            } }
            }
        }.padding(16).frame(maxWidth: 560, alignment: .leading).surface(16)
    }
    private func each<C: View>(@ViewBuilder _ f: @escaping (Visual.Item) -> C) -> some View { ForEach(v.items.indices, id: \.self) { f(v.items[$0]) } }
    private func bar(_ i: Visual.Item) -> some View {
        let top = max(v.items.map { max($0.number ?? 0, $0.target ?? 0) }.max() ?? 1, 0.0001), x = i.number ?? 0
        return VStack(alignment: .leading, spacing: 6) {
            HStack { Text(i.label); Spacer(); Text(v.shown(x) + (i.target.map { " / " + v.shown($0) } ?? "")).foregroundStyle(.secondary).monospacedDigit() }.font(.app(.callout))
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.08))
                    Capsule().fill(Color.brand).frame(width: x > 0 ? max(8, g.size.width * x / top) : 0)
                    if let t = i.target, t > 0 { Capsule().fill(Color.primary).frame(width: 2, height: 14).offset(x: g.size.width * t / top - 2) }
                }
            }.frame(height: 8)
        }.accessibilityElement(children: .combine)
    }
    /// Points are placed by position, so two with the same label stay apart.
    private var line: some View {
        let n = v.items.count, step = max(1, Int((Double(n) / 6).rounded(.up)))
        return Chart(v.items.indices, id: \.self) { k in
            LineMark(x: .value("When", k), y: .value(v.title, v.items[k].number ?? 0)).lineStyle(.init(lineWidth: 2, lineCap: .round, lineJoin: .round))
            PointMark(x: .value("When", k), y: .value(v.title, v.items[k].number ?? 0)).symbolSize(50)
                .annotation(position: .top) { if k == n - 1 { Text(v.shown(v.items[k].number ?? 0)).font(.app(.caption).weight(.semibold)) } }
        }
        .foregroundStyle(Color.brand).chartXScale(domain: -0.3...(Double(n) - 0.7)).chartYScale(domain: .automatic(includesZero: true))
        .chartXAxis { AxisMarks(values: Array(stride(from: 0, to: n, by: step))) { a in AxisValueLabel(centered: false) { if let k = a.as(Int.self), v.items.indices.contains(k) { Text(v.items[k].label) } } } }
        .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) }
        .frame(height: 170)
    }
}

/// The morning brief: written once a day, the first time Today is opened before noon, and shared by every device.
struct MorningBriefCard: View {
    @State private var store = Store.shared
    @State private var busy = false
    var body: some View {
        let key = Date().dayKey, b = store.data.brief.flatMap { $0.id == key ? $0 : nil }
        Group {
            if store.data.prefs.morningBrief != false, busy || b != nil, b?.hidden != true {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Morning brief").font(.app(.caption).weight(.medium)).foregroundStyle(.secondary)
                    if let b {
                        CoachReply(text: b.text)
                        HStack(spacing: 8) {
                            Button("Reply") {
                                if !store.data.chat.contains(where: { $0.text == b.text }) { store.data.chat.append(ChatMsg(role: "assistant", text: b.text)) }
                                Nav.shared.page = .coach
                            }.buttonStyle(PillButton())
                            Button("Hide") { store.data.brief?.hidden = true }.buttonStyle(.plain).foregroundStyle(.secondary).padding(.horizontal, 8)
                        }
                    } else { Text("Your coach is writing it…").foregroundStyle(.secondary) }
                }.padding(20).frame(maxWidth: .infinity, alignment: .leading).surface(20)
            }
        }
        .task(id: key) {
            let u = UserDefaults.standard, d = store.data
            guard b == nil, !busy, !Store.isTesting, d.prefs.morningBrief != false, u.string(forKey: "briefTried") != key,
                  4..<12 ~= Calendar.current.component(.hour, from: Date()), !(d.goals.isEmpty && d.tasks.isEmpty) else { return }
            u.set(key, forKey: "briefTried"); busy = true
            _ = try? await Coach.brief(); busy = false   // a failed brief stays out of the way; the coach page shows why
        }
    }
}
