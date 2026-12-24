import SwiftUI
import UIKit

/// The iPhone Duo's hinge, read from UIKit: how far it's open and where the fold sits on screen.
/// Every other device leaves it at `.flat` with no fold, so layouts just fall back to their normal shape.
@Observable @MainActor final class Fold {
    enum Posture { case flat, closed, tabletop, book }   // tabletop: fold runs across; book: fold runs down
    var status: Int = 0          // UIHinge.Status raw value: 0 unknown, 1 closed, 2 partly open, 3 fully open
    var angle: CGFloat = .pi     // radians; .pi = flat
    var rect: CGRect? = nil      // the fold in the window's coordinates, padded by its margins

    var isHorizontal: Bool { rect.map { $0.width > $0.height } ?? false }
    var posture: Posture {
        guard let _ = rect else { return status == 1 ? .closed : .flat }
        guard status == 2 else { return .flat }
        return isHorizontal ? .tabletop : .book
    }
}

private struct FoldKey: EnvironmentKey { static let defaultValue: Fold? = nil }
extension EnvironmentValues { var fold: Fold? { get { self[FoldKey.self] } set { self[FoldKey.self] = newValue } } }

/// An invisible full-window view that listens to the hinge and the fold region and fills in `Fold`.
struct FoldReader: UIViewRepresentable {
    let fold: Fold
    func makeUIView(context: Context) -> Probe { Probe(fold: fold) }
    func updateUIView(_ v: Probe, context: Context) {}

    final class Probe: UIView {
        let fold: Fold
        init(fold: Fold) {
            self.fold = fold
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            if #available(iOS 27.1, *) {
                addInteraction(UIHingeInteraction { [weak self] _, update in
                    guard let self else { return }
                    self.fold.status = update.hinge?.status.rawValue ?? 0
                    self.fold.angle = update.hinge?.angle ?? .pi
                    self.readRegion()
                })
            }
        }
        required init?(coder: NSCoder) { fatalError() }
        override func layoutSubviews() { super.layoutSubviews(); readRegion() }
        override func didMoveToWindow() { super.didMoveToWindow(); readRegion() }

        func readRegion() {
            guard #available(iOS 27.1, *), let window else { return }
            let r = window.reservedRegions(kind: .division).first { $0.isActive }
            let new = r.map { $0.frame.inset(by: UIEdgeInsets(top: -$0.margins.top, left: -$0.margins.left, bottom: -$0.margins.bottom, right: -$0.margins.right)) }
            if new != fold.rect { fold.rect = new }
        }
    }
}

/// Two panes that sit on either side of the fold when there is one, and in a plain split when there isn't.
/// `axis` is the direction panes are laid out in: .horizontal = side by side (book), .vertical = stacked (tabletop).
struct FoldSplit<First: View, Second: View>: View {
    var axis: Axis = .horizontal
    var ratio: CGFloat = 0.5           // first pane's share when there's no fold
    var spacing: CGFloat = 24
    @ViewBuilder var first: First
    @ViewBuilder var second: Second
    @Environment(\.fold) private var fold

    var body: some View {
        GeometryReader { geo in
            let frame = geo.frame(in: .global)
            let cut = cutLine(in: frame)
            if axis == .horizontal {
                HStack(spacing: 0) {
                    first.frame(width: cut.a)
                    Color.clear.frame(width: cut.gap)
                    second.frame(maxWidth: .infinity)
                }
            } else {
                VStack(spacing: 0) {
                    first.frame(height: cut.a)
                    Color.clear.frame(height: cut.gap)
                    second.frame(maxHeight: .infinity)
                }
            }
        }
    }

    /// Size of the first pane and of the gap, so the gap covers the fold exactly when the fold crosses this view.
    private func cutLine(in f: CGRect) -> (a: CGFloat, gap: CGFloat) {
        let length = axis == .horizontal ? f.width : f.height
        if let r = fold?.rect, r.intersects(f) {
            let along = axis == .horizontal ? (r.minX - f.minX, r.width) : (r.minY - f.minY, r.height)
            let foldRuns = axis == .horizontal ? r.height > r.width : r.width > r.height
            if foldRuns, along.0 > 0, along.0 + along.1 < length { return (along.0, along.1) }
        }
        return ((length - spacing) * ratio, spacing)
    }
}

/// Tabletop (half open, fold running across): the upright top half is something to glance at from across the desk.
struct TabletopGlance: View {
    @State private var focus = Focus.shared
    @State private var store = Store.shared
    var body: some View {
        let tint = store.goal(focus.goalID).map { goalColor($0.color) } ?? Color.brand
        VStack(spacing: 10) {
            if focus.active {
                Text(focus.phase == .rest ? "Break" : (focus.title.isEmpty ? "Focus" : focus.title)).font(.subheading).lineLimit(1)
                Text(focus.display).font(.system(size: 96, weight: .semibold, design: .serif)).monospacedDigit()
                    .minimumScaleFactor(0.4).lineLimit(1).foregroundStyle(focus.paused ? Color.secondary : tint.ink).contentTransition(.numericText())
                if focus.mode != .stopwatch { GoalBar(value: focus.progress, color: focus.phase == .rest ? goalPalette[4] : tint).frame(maxWidth: 420) }
                if focus.mode == .pomodoro { (Text("Round \(focus.cycle) of \(store.data.prefs.cycles)") + Text(verbatim: focus.paused ? " · " + L("Paused") : "")).font(.app(.callout)).foregroundStyle(.secondary) }
            } else {
                TimelineView(.everyMinute) { t in
                    VStack(spacing: 4) {
                        Text(t.date.formatted(.dateTime.weekday(.wide).month().day())).font(.overline).tracking(0.8).foregroundStyle(.secondary)
                        Text(t.date.formatted(date: .omitted, time: .shortened)).font(.system(size: 88, weight: .semibold, design: .serif)).monospacedDigit().minimumScaleFactor(0.4).lineLimit(1)
                        if let b = store.blocks(on: t.date).first(where: { $0.end > t.date }) {
                            Text("\(L(b.start <= t.date ? "Now" : "Next")) · \(b.title) · \(b.start.clock)").font(.app(.callout)).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
                Text("\(store.dayScore)% of today done").font(.app(.callout).weight(.semibold)).foregroundStyle(Color.good)
            }
        }
        .padding(.horizontal, 32).frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// Tabletop with a focus running: the flat bottom half becomes the controls, so the timer stays up top.
struct TabletopControls: View {
    @State private var focus = Focus.shared
    var body: some View {
        VStack(spacing: 20) {
            TimerButtons().buttonStyle(.bordered).controlSize(.extraLarge)
            if focus.phase == .work { Button("I got distracted", systemImage: "bolt.slash") { focus.noteDistraction() }.foregroundStyle(.secondary) }
            if focus.distractions > 0 { Text(focus.distractions == 1 ? "1 distraction noted" : "\(focus.distractions) distractions noted").font(.app(.caption)).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.chrome)
    }
}

extension Fold {
    /// For a view whose global frame is `f`: the height above the fold and the fold's height, when a tabletop fold crosses it.
    func tabletopCut(in f: CGRect) -> (top: CGFloat, gap: CGFloat)? {
        guard posture == .tabletop, let r = rect, r.minY > f.minY, r.maxY < f.maxY else { return nil }
        return (r.minY - f.minY, r.height)
    }
}

/// Keeps a single-column page off a vertical fold: if the crease runs through the view, the page moves to the wider side.
struct FoldSafe: ViewModifier {
    @Environment(\.fold) private var fold
    @State private var frame: CGRect = .zero
    func body(content: Content) -> some View {
        let inset = insets
        content.padding(.leading, inset.leading).padding(.trailing, inset.trailing)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
    }
    private var insets: (leading: CGFloat, trailing: CGFloat) {
        guard let r = fold?.rect, fold?.isHorizontal == false, r.minX > frame.minX, r.maxX < frame.maxX else { return (0, 0) }
        let left = r.minX - frame.minX, right = frame.maxX - r.maxX
        return left >= right ? (0, frame.maxX - r.minX) : (r.maxX - frame.minX, 0)
    }
}
extension View { func foldSafe() -> some View { modifier(FoldSafe()) } }
