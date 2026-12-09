#if os(macOS)
import AppKit
import Security
import SwiftUI
import UserNotifications

/// Checks GitHub Releases, installs a newer DMG in place, and restarts on request.
/// Only installs a build signed with the same identity as this one.
@MainActor @Observable final class Updater {
    static let shared = Updater()
    var busy = false
    var status = ""
    var installed: String?          // version waiting for a restart
    private static let api = URL(string: "https://api.github.com/repos/tapariapurv/bearing/releases/latest")!
    static let page = URL(string: "https://github.com/tapariapurv/bearing/releases/latest")!
    var current: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }

    nonisolated static func newer(_ a: String, than b: String) -> Bool { a.compare(b, options: .numeric) == .orderedDescending }

    /// Checks now and every 6 hours, installing quietly.
    func start() {
        Task { await check(manual: false) }
        Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { _ in Task { @MainActor in await Updater.shared.check(manual: false) } }
    }

    func check(manual: Bool) async {
        guard !busy, installed == nil else { if manual, installed != nil { promptRestart() }; return }
        busy = true; defer { busy = false }
        status = "Checking…"
        do {
            struct Release: Decodable { let tag_name: String; let assets: [Asset]; struct Asset: Decodable { let name: String; let browser_download_url: URL } }
            var req = URLRequest(url: Self.api); req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            let r = try JSONDecoder().decode(Release.self, from: try await URLSession.shared.data(for: req).0)
            let v = r.tag_name.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
            guard Self.newer(v, than: current), let dmg = r.assets.first(where: { $0.name.hasSuffix(".dmg") }) else {
                status = "Bearing \(current) is up to date."
                if manual { alert("You're up to date", "Bearing \(current) is the latest version.") }
                return
            }
            status = "Downloading Bearing \(v)…"
            let file = try await URLSession.shared.download(from: dmg.browser_download_url).0
            try await Task.detached { try Self.install(dmg: file, over: Bundle.main.bundleURL) }.value
            installed = v
            status = "Bearing \(v) is installed. Restart to use it."
            if manual { promptRestart() } else { notify(v) }
        } catch {
            status = "Couldn't update: \(error.localizedDescription)"
            if manual, alert("Couldn't update", "\(error.localizedDescription)\n\nYou can download the latest version from GitHub.", ok: "Open GitHub", cancel: "Cancel") { NSWorkspace.shared.open(Self.page) }
        }
    }

    func restart() {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        try? p.run()
        NSApp.terminate(nil)
    }

    private func promptRestart() {
        guard let v = installed else { return }
        if alert("Bearing \(v) is ready", "Restart now to finish updating.", ok: "Restart Now", cancel: "Later") { restart() }
    }
    private func notify(_ v: String) {
        let c = UNMutableNotificationContent(); c.title = "Bearing \(v) installed"; c.body = "It opens the next time you start Bearing."
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "update", content: c, trigger: nil))
    }
    @discardableResult private func alert(_ title: String, _ text: String, ok: String = "OK", cancel: String? = nil) -> Bool {
        NSApp.activate()
        let a = NSAlert(); a.messageText = title; a.informativeText = text; a.addButton(withTitle: ok)
        if let cancel { a.addButton(withTitle: cancel) }
        return a.runModal() == .alertFirstButtonReturn
    }

    enum Failure: LocalizedError {
        case step(String), unsigned
        var errorDescription: String? {
            switch self { case .step(let s): "\(s) failed."; case .unsigned: "The download isn't signed by the Bearing developer." }
        }
    }

    nonisolated private static func run(_ tool: String, _ args: [String]) throws {
        let p = Process(); p.executableURL = URL(fileURLWithPath: tool); p.arguments = args
        try p.run(); p.waitUntilExit()
        if p.terminationStatus != 0 { throw Failure.step(URL(fileURLWithPath: tool).lastPathComponent) }
    }

    /// Mounts the DMG, checks the app inside meets this app's own signing requirement, then swaps it in.
    nonisolated static func install(dmg: URL, over dest: URL) throws {
        let fm = FileManager.default
        let mount = fm.temporaryDirectory.appending(path: "bearing-update-\(UUID().uuidString)")
        try run("/usr/bin/hdiutil", ["attach", dmg.path, "-nobrowse", "-readonly", "-quiet", "-mountpoint", mount.path])
        defer { try? run("/usr/bin/hdiutil", ["detach", mount.path, "-quiet", "-force"]) }
        let app = mount.appending(path: "Bearing.app")
        try verify(app)
        let staged = dest.deletingLastPathComponent().appending(path: ".Bearing-update.app")
        try? fm.removeItem(at: staged)
        try run("/usr/bin/ditto", [app.path, staged.path])
        try verify(staged)
        _ = try fm.replaceItemAt(dest, withItemAt: staged)
    }

    nonisolated private static func verify(_ app: URL) throws {
        var me: SecCode?, mine: SecStaticCode?, req: SecRequirement?, theirs: SecStaticCode?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me,
              SecCodeCopyStaticCode(me, [], &mine) == errSecSuccess, let mine,
              SecCodeCopyDesignatedRequirement(mine, [], &req) == errSecSuccess, let req,
              SecStaticCodeCreateWithPath(app as CFURL, [], &theirs) == errSecSuccess, let theirs,
              SecStaticCodeCheckValidity(theirs, SecCSFlags(rawValue: kSecCSCheckAllArchitectures), req) == errSecSuccess
        else { throw Failure.unsigned }
    }
}

struct UpdateSettings: View {
    @State private var u = Updater.shared
    var body: some View {
        Section {
            HStack {
                Text("Version \(u.current)")
                Spacer()
                if u.installed != nil { Button("Restart to Update") { u.restart() } }
                else { Button("Check for Updates…") { Task { await u.check(manual: true) } }.disabled(u.busy) }
            }
        } header: { Text("Updates") } footer: {
            Text(u.status.isEmpty ? "Bearing checks for updates on its own and installs them in the background." : u.status).font(.app(.caption)).foregroundStyle(.secondary)
        }
    }
}
#endif
