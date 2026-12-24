import SwiftUI
import AVFoundation

// Bearing's own controls. Set once at the root, so screens don't restyle anything.

extension Color { static let onBrand = dyn(0xFFFFFF, 0x06140E) }

/// Type: Avenir Next for everything you read and tap (warm, geometric, built into iOS and macOS),
/// New York for titles and big moments, tabular digits for times and numbers.
/// Every style is tied to a text style, so it all follows Dynamic Type.
extension Font {
    static let uiFace = "AvenirNext-Regular"
    static func app(_ style: TextStyle) -> Font {
        #if os(iOS)
        let sizes: [TextStyle: CGFloat] = [.largeTitle: 34, .title: 28, .title2: 22, .title3: 20, .headline: 17, .subheadline: 15, .body: 17, .callout: 16, .footnote: 13, .caption: 12, .caption2: 11]
        #else
        let sizes: [TextStyle: CGFloat] = [.largeTitle: 26, .title: 22, .title2: 17, .title3: 15, .headline: 13, .subheadline: 11, .body: 13, .callout: 12, .footnote: 10, .caption: 10, .caption2: 10]
        #endif
        let f = Font.custom(uiFace, size: (sizes[style] ?? 13) * 1.06, relativeTo: style)   // Avenir sits a touch small next to SF
        return style == .headline ? f.weight(.semibold) : f.weight(.medium)
    }
    /// Fixed-size UI text (dense Mac rows), still in the app face.
    static func app(size: CGFloat, weight: Weight = .medium) -> Font { .custom(uiFace, size: size * 1.06).weight(weight) }
    static let display = Font.system(.largeTitle, design: .serif, weight: .bold)
    static let heading = Font.system(.title2, design: .serif, weight: .semibold)
    static let subheading = Font.system(.title3, design: .serif, weight: .semibold)
    static let stat = Font.system(.largeTitle, design: .serif, weight: .semibold).monospacedDigit()
    static let overline = Font.app(.caption).weight(.bold)
}
extension EnvironmentValues { @Entry var fillRow = false }

extension View {
    func bearingStyle() -> some View {
        tint(.brand).preferredColorScheme(Store.shared.data.prefs.appearance.map { $0 == "dark" ? .dark : .light }).buttonStyle(QuietButton()).toggleStyle(SwitchToggle()).font(.app(.body)).foregroundStyle(Color.text ?? .primary)
    }
    func field() -> some View { modifier(FieldStyle()) }
}

private struct PressHover<Content: View>: View {
    var pressed: Bool
    @ViewBuilder var content: (Bool) -> Content
    @State private var hover = false
    var body: some View {
        content(hover).onHover { hover = $0 }
            .scaleEffect(pressed ? 0.97 : 1).animation(.easeOut(duration: 0.1), value: pressed)
    }
}

struct QuietButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration c: Configuration) -> some View {
        PressHover(pressed: c.isPressed) { hover in
            c.label.font(.app(.callout).weight(.medium))
                .padding(.horizontal, 12).padding(.vertical, 5)
                .background(Color.primary.opacity(hover && enabled ? 0.12 : 0.07), in: .capsule).contentShape(.capsule)
                .opacity(enabled ? 1 : 0.4)
        }
    }
}

struct FieldStyle: ViewModifier {
    @FocusState private var focused: Bool
    func body(content: Content) -> some View {
        content.textFieldStyle(.plain).labelsHidden().focused($focused)
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(Color.primary.opacity(0.05), in: .rect(cornerRadius: 9))
            .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(focused ? Color.brand : Color.primary.opacity(0.08), lineWidth: focused ? 1.5 : 1) }
    }
}

struct SwitchToggle: ToggleStyle {
    @Environment(\.fillRow) private var fill
    /// The system switch: Liquid Glass on macOS 26 and iOS 26, tinted Bearing green.
    func makeBody(configuration c: Configuration) -> some View {
        HStack(spacing: 10) {
            c.label
            if fill { Spacer(minLength: 8) }
            Toggle("", isOn: c.$isOn).labelsHidden().toggleStyle(.switch).tint(.brand)
        }
    }
}

struct CheckToggle: ToggleStyle {
    func makeBody(configuration c: Configuration) -> some View {
        Button { c.isOn.toggle() } label: {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 5).fill(c.isOn ? Color.brand : Color.primary.opacity(0.1)).frame(width: 18, height: 18)
                    .overlay { if c.isOn { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Color.onBrand) } }
                c.label
            }.contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityAddTraits(.isToggle).accessibilityValue(c.isOn ? "On" : "Off")
    }
}

struct ChipToggle: ToggleStyle {
    func makeBody(configuration c: Configuration) -> some View {
        Button { c.isOn.toggle() } label: {
            c.label.font(.app(.callout).weight(.medium)).foregroundStyle(c.isOn ? Color.onBrand : .primary)
                .padding(.horizontal, 12).padding(.vertical, 5)
                .background(c.isOn ? Color.brand : Color.primary.opacity(0.07), in: .capsule).contentShape(.capsule)
        }
        .buttonStyle(.plain).accessibilityAddTraits(.isToggle).accessibilityValue(c.isOn ? "On" : "Off")
    }
}

struct Opt<T: Hashable>: Hashable {
    var title: String, value: T, color: Color?
    init(_ title: String.LocalizationValue, _ value: T, _ color: Color? = nil) { self.init(verbatim: String(localized: title), value, color) }
    @_disfavoredOverload init(_ title: String, _ value: T, _ color: Color? = nil) { self.init(verbatim: title, value, color) }
    init(verbatim title: String, _ value: T, _ color: Color? = nil) { self.title = title; self.value = value; self.color = color }
}

struct Segments<T: Hashable>: View {
    @Binding var selection: T
    var options: [Opt<T>]
    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.self) { o in
                let on = o.value == selection
                Button { selection = o.value } label: {
                    Text(o.title).font(.app(.callout).weight(on ? .semibold : .medium)).lineLimit(1).minimumScaleFactor(0.8)
                        .foregroundStyle(on ? Color.onBrand : .secondary)
                        .frame(maxWidth: .infinity).padding(.horizontal, 8).padding(.vertical, 5)
                        .background(on ? Color.brand : .clear, in: .capsule).contentShape(.capsule)
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3).background(Color.primary.opacity(0.06), in: .capsule)
    }
}

struct Dropdown<T: Hashable>: View {
    var label: String
    @Binding var selection: T
    var options: [Opt<T>]
    init(_ label: String, selection: Binding<T>, options: [Opt<T>]) { self.label = label; _selection = selection; self.options = options }
    var body: some View {
        let current = options.first { $0.value == selection }
        LabeledContent(label) {
            Menu {
                ForEach(options, id: \.self) { o in
                    Button { selection = o.value } label: {
                        if o.value == selection { Label(o.title, systemImage: "checkmark") } else { Text(o.title) }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    if let c = current?.color { Circle().fill(c).frame(width: 8, height: 8) }
                    Text(current?.title ?? "Choose…").font(.app(.callout).weight(.medium)).lineLimit(1)
                    Spacer(minLength: 2)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12).padding(.vertical, 5)
                .background(Color.primary.opacity(0.07), in: .capsule).contentShape(.capsule)
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).accessibilityLabel(L(label))
        }
    }
}

struct Step<V: Numeric & Comparable>: View {
    var label: String
    @Binding var value: V
    var range: ClosedRange<V>
    var step: V
    @Environment(\.fillRow) private var fill
    init(_ label: String.LocalizationValue, value: Binding<V>, in range: ClosedRange<V>, step: V = 1) { self.label = String(localized: label); _value = value; self.range = range; self.step = step }
    var body: some View {
        HStack(spacing: 10) {
            Text(label).monospacedDigit().lineLimit(1).fixedSize()
            if fill { Spacer(minLength: 8) }
            HStack(spacing: 0) {
                button("minus", String(localized: "Decrease \(label)"), value > range.lowerBound) { value = max(range.lowerBound, value - step) }
                Color.primary.opacity(0.12).frame(width: 1, height: 12)
                button("plus", String(localized: "Increase \(label)"), value < range.upperBound) { value = min(range.upperBound, value + step) }
            }
            .background(Color.primary.opacity(0.07), in: .capsule)
        }
    }
    private func button(_ icon: String, _ a11y: String, _ on: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Image(systemName: icon).font(.system(size: 9, weight: .bold)).frame(width: 26, height: 22).contentShape(.rect)
        }
        .buttonStyle(.plain).disabled(!on).opacity(on ? 1 : 0.35).accessibilityLabel(a11y)
    }
}

struct Bar: View {
    @Binding var value: Double
    var body: some View {
        GeometryReader { g in
            let knob: CGFloat = 12
            let x = (g.size.width - knob) * CGFloat(min(1, max(0, value)))
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.1)).frame(height: 6)
                Capsule().fill(Color.brand).frame(width: x + knob / 2, height: 6)
                Circle().fill(.white).shadow(color: .black.opacity(0.25), radius: 1.5, y: 0.5).frame(width: knob, height: knob).offset(x: x)
            }
            .frame(maxHeight: .infinity).contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0).onChanged { value = min(1, max(0, Double(($0.location.x - knob / 2) / (g.size.width - knob)))) })
        }
        .frame(height: 18)
        .accessibilityElement().accessibilityValue("\(Int(value * 100)) percent")
        .accessibilityAdjustableAction { value = min(1, max(0, value + ($0 == .increment ? 0.1 : -0.1))) }
    }
}

struct SidebarRow<Icon: View>: View {
    var title: String
    var selected: Bool
    var action: () -> Void
    @ViewBuilder var icon: Icon
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                icon
                Text(L(title)).font(.system(size: 13, weight: selected ? .semibold : .regular)).lineLimit(1)
                    .foregroundStyle(selected ? Color.brand.ink : .primary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8).padding(.vertical, 6)
            .background(selected ? Color.brand.wash : hover ? Color.primary.opacity(0.05) : .clear, in: .rect(cornerRadius: 8))
            .contentShape(.rect)
        }
        .buttonStyle(.plain).onHover { hover = $0 }.accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A task's check circle. Checking it pops, bursts and chimes, then marks the task done once the moment has played.
struct CheckButton: View {
    let done: Bool
    var tint: Color = .secondary
    var size: CGFloat = 18
    let action: () -> Void
    @State private var popping = false
    @State private var burst = false
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        Button {
            guard !done else { return action() }
            Chime.play()
            withAnimation(.spring(duration: 0.35, bounce: 0.5)) { popping = true }
            if !still { burst = false; withAnimation(.easeOut(duration: 0.45)) { burst = true } }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.42) { action(); popping = false; burst = false }
        } label: {
            let on = done || popping
            ZStack {
                Circle().stroke(Color.good, lineWidth: 2).scaleEffect(burst ? 2.1 : 0.8).opacity(burst ? 0 : (popping ? 0.8 : 0))
                ForEach(0..<6, id: \.self) { i in
                    Circle().fill(Color.good).frame(width: 3.5, height: 3.5)
                        .offset(y: burst ? -size * 1.05 : -size * 0.4).rotationEffect(.degrees(Double(i) * 60 + 30)).opacity(burst ? 0 : (popping ? 1 : 0))
                }
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: size))
                    .foregroundStyle(on ? Color.good : tint).scaleEffect(popping ? 1.18 : 1).contentTransition(.symbolEffect(.replace))
            }.frame(width: size + 4, height: size + 4).contentShape(.circle)
        }.buttonStyle(.plain).sensoryFeedback(trigger: popping) { _, new in new ? .success : nil }
    }
}

/// A short rising two-note chime, made once in memory.
enum Chime {
    private static let player: AVAudioPlayer? = {
        let rate = 44100.0, n = Int(rate * 0.42)
        var pcm = [Int16](repeating: 0, count: n)
        for (f, start) in [(1318.5, 0.0), (1975.5, 0.07)] {   // E6 then B6
            for i in Int(start * rate)..<n {
                let t = Double(i) / rate - start, env = min(1, t * 400) * exp(-t * 9)
                let v = (sin(2 * .pi * f * t) + 0.25 * sin(4 * .pi * f * t)) * env * 0.22
                pcm[i] = Int16(clamping: Int(Double(pcm[i]) + v * 32767))
            }
        }
        var d = Data("RIFF".utf8); func u32(_ x: Int) { withUnsafeBytes(of: UInt32(x).littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ x: Int) { withUnsafeBytes(of: UInt16(x).littleEndian) { d.append(contentsOf: $0) } }
        u32(36 + n * 2); d.append(contentsOf: "WAVEfmt ".utf8); u32(16); u16(1); u16(1); u32(Int(rate)); u32(Int(rate) * 2); u16(2); u16(16)
        d.append(contentsOf: "data".utf8); u32(n * 2); pcm.withUnsafeBytes { d.append(contentsOf: $0) }
        let p = try? AVAudioPlayer(data: d); p?.prepareToPlay(); return p
    }()
    static func play() { guard !Store.isTesting, let p = player else { return }; p.currentTime = 0; p.play() }
}
