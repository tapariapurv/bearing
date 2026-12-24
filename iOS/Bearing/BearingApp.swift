import SwiftUI
import UserNotifications

/// The phone app runs the same Store, Coach, sync and integrations as the Mac; only the layout differs.
@main struct BearingApp: App {
    @Environment(\.scenePhase) private var phase
    init() {
        if Store.isTesting { Snapshot.demo() } else { CheckIns.shared.start() }
        // Navigation titles in New York, matching the app's serif headings.
        func serif(_ style: UIFont.TextStyle) -> UIFont {
            let d = UIFont.preferredFont(forTextStyle: style).fontDescriptor
            return UIFont(descriptor: (d.withDesign(.serif) ?? d).withSymbolicTraits(.traitBold) ?? d, size: 0)
        }
        UINavigationBar.appearance().largeTitleTextAttributes = [.font: serif(.largeTitle)]
        UINavigationBar.appearance().titleTextAttributes = [.font: serif(.headline)]
    }
    var body: some Scene {
        WindowGroup {
            PhoneRoot().onChange(of: phase, initial: true) {
                guard phase == .active else { if phase == .background { Store.shared.saveNow() }; return }
                CheckIns.shared.refresh(); Todoist.shared.nudge(); Task { await Sync.pull() }
            }
            .task {
                guard !Store.isTesting else { return }
                Todoist.shared.start(); Apps.shared.start()
                if GoogleCalendar.shared.connected { GoogleCalendar.shared.start() }
                if CalendarService.shared.granted { await CalendarService.shared.request() }
                _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            }
        }
    }
}

struct PhoneRoot: View {
    @State private var nav = Nav.shared
    @State private var store = Store.shared
    @State private var focus = Focus.shared
    @State private var fold = Fold()
    private let more: [(Page, String, String)] = [(.week, "Week", "calendar"), (.goals, "Goals", "scope"), (.journal, "Journal", "book"),
                                                  (.capture, "Capture", "waveform"), (.insights, "Insights", "chart.bar"), (.projects, "Classes & Projects", "folder"), (.month, "Month", "calendar.badge.clock"), (.views, "Views", "square.grid.2x2")]
    @State private var tab = CommandLine.arguments.contains("--tasks") ? "Tasks" : "Today"   // --tasks: open on Tasks (screenshots)
    var body: some View {
        Group {
            if store.data.prefs.profile == nil || store.data.prefs.onboarded == false { Onboarding() }
            else {
                // Tabletop on the Duo: a glance above the fold, the app (or focus controls) below it, nothing on the crease.
                GeometryReader { geo in
                    let cut = fold.tabletopCut(in: geo.frame(in: .global))
                    VStack(spacing: 0) {
                        if let cut { TabletopGlance().frame(height: cut.top).background(Color.chrome); Color.chrome.frame(height: cut.gap) }
                        ZStack {
                            tabs.opacity(cut != nil && focus.active ? 0 : 1).allowsHitTesting(!(cut != nil && focus.active)).accessibilityHidden(cut != nil && focus.active)
                            if cut != nil && focus.active { TabletopControls() }
                        }
                    }
                }.animation(.smooth(duration: 0.3), value: fold.posture == .tabletop)
            }
        }
        .background(FoldReader(fold: fold).ignoresSafeArea().allowsHitTesting(false))
        .environment(\.fold, fold)
        .sheet(isPresented: $nav.seasonSetup) { SeasonSetup().bearingStyle() }
        .sheet(isPresented: $nav.dailySync) { DailySync().bearingStyle() }
        .sheet(isPresented: $nav.reflect) { ReflectView().bearingStyle() }
        .sheet(isPresented: $nav.weekReview) { WeekReviewView().bearingStyle() }
        .sheet(isPresented: $nav.lifeCheck) { LifeCheckView().bearingStyle() }
        .sheet(item: $nav.checkIn) { CheckInForm(item: $0).bearingStyle() }
        .onOpenURL { u in if let t = ["today": "Today", "tasks": "Tasks", "focus": "Focus", "coach": "Coach"][u.host ?? ""] { tab = t } }
        .onChange(of: "\(focus.phase)\(focus.paused)\(focus.title)\(focus.cycle)", initial: true) { LiveFocus.sync() }
        .task {
            WatchLink.shared.start(); WidgetBridge.publish()
            if Store.isTesting, CommandLine.arguments.contains("--focus") { focus.begin(title: "Outline chapter 7", goal: store.data.goals.first?.id, task: nil) }   // screenshots of the Live Activity
        }
        .bearingStyle()
    }

    private var tabs: some View {
                TabView(selection: $tab) {
                    Tab("Today", systemImage: "sun.max", value: "Today") {
                        NavigationStack {
                            PhoneToday().toolbar {
                                NavigationLink { SettingsView().navigationTitle("Settings") } label: {
                                    if let p = store.data.prefs.profile { Avatar(profile: p, size: 32) }
                                }.accessibilityLabel("Settings")
                            }.toolbarTitleDisplayMode(.inline)
                        }
                    }
                    Tab("Tasks", systemImage: "checklist", value: "Tasks") { NavigationStack { PageView(page: .tasks).foldSafe().navigationTitle("Tasks").background(Color.chrome) } }
                    Tab("Focus", systemImage: "timer", value: "Focus") { NavigationStack { PageView(page: .focus).foldSafe().navigationTitle("Focus").background(Color.chrome) } }
                    Tab("Coach", systemImage: "sparkles", value: "Coach") { NavigationStack { PageView(page: .coach).foldSafe().navigationTitle("Coach").background(Color.chrome) } }
                    if UIDevice.current.userInterfaceIdiom == .pad {
                        // iPad: every page has its own place in the sidebar instead of hiding under More.
                        TabSection("Plan and reflect") {
                            ForEach(more, id: \.0) { p in
                                Tab(L(p.1), systemImage: p.2, value: p.1) { NavigationStack { PageView(page: p.0).navigationTitle(L(p.1)).background(Color.chrome) } }
                                    .defaultVisibility(.hidden, for: .tabBar)
                            }
                        }
                        Tab("Settings", systemImage: "gear", value: "Settings") { NavigationStack { SettingsView().navigationTitle("Settings") } }
                            .defaultVisibility(.hidden, for: .tabBar)
                    } else {
                    Tab("More", systemImage: "square.grid.2x2", value: "More") {
                        NavigationStack {
                            List {
                                Section {
                                    ForEach(more, id: \.0) { p in NavigationLink { PageView(page: p.0).foldSafe().navigationTitle(L(p.1)).background(Color.chrome) } label: { Label(L(p.1), systemImage: p.2) } }
                                }
                                Section { NavigationLink { SettingsView().navigationTitle("Settings") } label: { Label("Settings", systemImage: "gear") } }
                            }.navigationTitle("More")
                        }
                    }
                    }
                }
                .tabViewStyle(.sidebarAdaptable)   // iPhone Duo open and iPad: a sidebar; closed: the tab bar
                .minimizeOnScroll()
    }
}

private extension View {
    @ViewBuilder func minimizeOnScroll() -> some View {
        if #available(iOS 26, *) { tabBarMinimizeBehavior(.onScrollDown) } else { self }
    }
}
