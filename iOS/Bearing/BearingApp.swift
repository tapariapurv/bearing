import SwiftUI
import UserNotifications

/// The phone app runs the same Store, Coach, sync and integrations as the Mac; only the layout differs.
@main struct BearingApp: App {
    @Environment(\.scenePhase) private var phase
    init() {
        if Store.isTesting { Snapshot.demo() }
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
                Todoist.shared.nudge(); Task { await Sync.pull() }
            }
            .task {
                guard !Store.isTesting else { return }
                Todoist.shared.start()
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
    private let more: [(Page, String, String)] = [(.week, "Week", "calendar"), (.goals, "Goals", "scope"), (.journal, "Journal", "book"),
                                                  (.capture, "Capture", "waveform"), (.insights, "Insights", "chart.bar"), (.projects, "Classes & Projects", "folder")]
    @State private var tab = CommandLine.arguments.contains("--tasks") ? "Tasks" : "Today"   // --tasks: open on Tasks (screenshots)
    var body: some View {
        Group {
            if store.data.prefs.profile == nil { NavigationStack { WelcomeView() } }
            else {
                TabView(selection: $tab) {
                    Tab("Today", systemImage: "sun.max", value: "Today") {
                        NavigationStack {
                            PhoneToday().toolbar {
                                NavigationLink { SettingsView().navigationTitle("Settings") } label: {
                                    Text(store.data.prefs.profile?.initials ?? "").font(.caption.weight(.bold)).foregroundStyle(Color.onBrand)
                                        .frame(width: 30, height: 30).background(Color.brand, in: .circle)
                                }.accessibilityLabel("Settings")
                            }.toolbarTitleDisplayMode(.inline)
                        }
                    }
                    Tab("Tasks", systemImage: "checklist", value: "Tasks") { NavigationStack { PageView(page: .tasks).navigationTitle("Tasks").background(Color.chrome) } }
                    Tab("Focus", systemImage: "timer", value: "Focus") { NavigationStack { PageView(page: .focus).navigationTitle("Focus").background(Color.chrome) } }
                    Tab("Coach", systemImage: "sparkles", value: "Coach") { NavigationStack { PageView(page: .coach).navigationTitle("Coach").background(Color.chrome) } }
                    Tab("More", systemImage: "square.grid.2x2", value: "More") {
                        NavigationStack {
                            List {
                                Section {
                                    ForEach(more, id: \.0) { p in NavigationLink { PageView(page: p.0).navigationTitle(p.1).background(Color.chrome) } label: { Label(p.1, systemImage: p.2) } }
                                }
                                Section { NavigationLink { SettingsView().navigationTitle("Settings") } label: { Label("Settings", systemImage: "gear") } }
                            }.navigationTitle("More")
                        }
                    }
                }
                .tabBarMinimizeBehavior(.onScrollDown)
            }
        }
        .sheet(isPresented: $nav.seasonSetup) { SeasonSetup().bearingStyle() }
        .sheet(isPresented: $nav.dailySync) { DailySync().bearingStyle() }
        .sheet(isPresented: $nav.reflect) { ReflectView().bearingStyle() }
        .bearingStyle()
    }
}
