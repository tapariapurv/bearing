import JavaScriptCore
import SwiftUI
import WebKit

// Plugins run here as they do on the web: web/app/pluginlib.js decides what a plugin may see and ask for, and web/app/plugin.html runs it with no network.

struct PluginInfo: Decodable, Identifiable, Hashable { var id: String, name: String, about: String, access: [String], code: String }

@MainActor enum Plugins {
    private static let js: JSContext = {
        let c = JSContext()!
        c.evaluateScript(Script.source("pluginlib").replacingOccurrences(of: "(?m)^export ", with: "", options: .regularExpression) + """

        const json = x => JSON.stringify(x ?? null)
        const C = { addTask: (d, x) => d.asked.push({ task: x.title, at: x.due }), setDone: (d, x) => d.asked.push({ done: x.id }), addBlock: (d, b) => d.asked.push({ block: b.title, at: b.start, minutes: b.minutes }) }
        const seen = (data, access) => json(view(JSON.parse(data), JSON.parse(access)))
        // What a plugin asked for, checked by act(), as a list of plain changes.
        const ask = (p, m, ids, left) => { try { p = JSON.parse(p); m = JSON.parse(m); const b = { left }, mine = { id: p.id }, d = { asked: [], prefs: { plugins: [mine] }, tasks: JSON.parse(ids).map(id => ({ id })) }
          act(C, p, m.method, m.arg, b)(d); return json({ asked: mine.store === undefined ? d.asked : [{ store: mine.store }], left: b.left }) } catch (e) { return json({ error: String(e.message || e) }) } }
        """)
        return c
    }()
    private static func call(_ f: String, _ a: Any...) -> String { js.evaluateScript(f)?.call(withArguments: a)?.toString() ?? "null" }
    private static func read<T: Decodable>(_ s: String) -> T? { try? JSONDecoder().decode(T.self, from: Data(s.utf8)) }
    private static func text(_ x: some Encodable) -> String { (try? Store.encoder.encode(x)).map { String(decoding: $0, as: UTF8.self) } ?? "null" }

    static let library: [PluginInfo] = read(js.evaluateScript("json(LIBRARY)")?.toString() ?? "") ?? []
    static let access: [String: String] = read(js.evaluateScript("json(ACCESS)")?.toString() ?? "") ?? [:]
    static func header(_ code: String) -> PluginInfo? { read(js.evaluateScript("c => json(header(c))")?.call(withArguments: [code])?.toString() ?? "") }
    static func info(_ x: PluginItem) -> PluginInfo? { x.code.map(header) ?? library.first { $0.id == x.id } }
    /// Only what the plugin's access covers, as JSON.
    static func view(_ d: AppData, _ access: [String]) -> String { access.contains { $0 != "write" } ? call("seen", text(d), text(access)) : "{}" }

    struct Ask: Decodable { var task: String?, done: String?, block: String?, at: String?, minutes: Double?, store: String? }
    struct Answer: Decodable { var asked: [Ask]?, left: Int?, error: String? }
    /// Carries out one request. Returns what went wrong, or nil.
    static func handle(_ p: PluginInfo, _ message: String, left: inout Int, in s: Store) -> String? {
        struct Mini: Encodable { var id: String, access: [String] }
        guard let a: Answer = read(call("ask", text(Mini(id: p.id, access: p.access)), message, text(s.data.tasks.filter { !$0.done }.map(\.id.uuidString)), left)) else { return L("That did not work") }
        if let l = a.left { left = l }
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        for x in a.asked ?? [] {
            let at = x.at.flatMap(f.date(from:))
            if let t = x.task { s.addTask(t, due: at) }
            if let id = x.done, let t = s.data.tasks.first(where: { $0.id.uuidString == id }) { s.toggleDone(t) }
            if let b = x.block, let at { s.addBlock(Block(title: b, start: at, end: at + (x.minutes ?? 30) * 60)) }
            if let v = x.store, let i = s.data.prefs.plugins?.firstIndex(where: { $0.id == p.id }) { s.data.prefs.plugins![i].store = v }
        }
        return a.error
    }
}

struct PluginsView: View {
    @State private var store = Store.shared
    @State private var code = ""
    @State private var asking: PluginInfo?
    @State private var removing: String?
    @State private var note: String?
    @State private var picking = false
    var body: some View {
        let mine = store.data.prefs.plugins ?? []
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(mine, id: \.id) { x in
                    if let p = Plugins.info(x) {
                        box {
                            HStack { Text(L(p.name)).font(.app(.headline)); Spacer(); Button("Remove") { removing = x.id }.buttonStyle(QuietButton()) }
                            PluginFrame(p: p, saved: x.store).id(x.code ?? x.id)
                        }
                    }
                }
                Text("Plugin library").font(.app(.headline)).padding(.top, 6)
                ForEach(Plugins.library.filter { p in !mine.contains { $0.id == p.id } }) { p in
                    box {
                        HStack { Text(L(p.name)).font(.app(.callout).weight(.semibold)); Spacer(); Button("Add") { add(p) }.buttonStyle(QuietButton()) }
                        Text(L(p.about)).font(.app(.callout)); Text(rights(p)).font(.app(.caption)).foregroundStyle(.secondary)
                    }
                }
                Text("Add your own").font(.app(.headline)).padding(.top, 6)
                box {
                    Text("Paste a plugin's code or choose its file. It runs apart from Bearing, with no internet access, and sees only what it lists.").font(.app(.caption)).foregroundStyle(.secondary)
                    TextField("Plugin code", text: $code, axis: .vertical).lineLimit(4...8).font(.system(.caption, design: .monospaced)).autocorrectionDisabled()
                    HStack {
                        Button("Add plugin") { check(code) }.disabled(code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        Button("Choose a file") { picking = true }
                    }
                    if let note { Text(verbatim: note).font(.app(.caption)).foregroundStyle(.secondary) }
                }
            }.padding(18).frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.javaScript, .plainText]) { r in
            guard case .success(let u) = r else { return }
            let open = u.startAccessingSecurityScopedResource(); defer { if open { u.stopAccessingSecurityScopedResource() } }
            check((try? String(contentsOf: u, encoding: .utf8)) ?? "")
        }
        .alert(asking?.name ?? "", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), presenting: asking) { p in
            Button("Add plugin") { add(p); code = "" }; Button("Cancel", role: .cancel) {}
        } message: { p in Text(verbatim: [p.about, rights(p), L("Only add code you trust.")].filter { !$0.isEmpty }.joined(separator: "\n")) }
        .alert("Remove this plugin and what it saved?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { id in
            Button("Remove", role: .destructive) { put(mine.filter { $0.id != id }) }; Button("Cancel", role: .cancel) {}
        }
    }
    private func box<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8, content: c).padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.surface, in: .rect(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.primary.opacity(0.07)))
    }
    private func rights(_ p: PluginInfo) -> String { p.access.isEmpty ? L("Sees none of your data") : p.access.compactMap { Plugins.access[$0] }.map(L).joined(separator: " · ") }
    private func put(_ l: [PluginItem]) { store.data.prefs.plugins = l.isEmpty ? nil : l }
    private func add(_ p: PluginInfo) { put((store.data.prefs.plugins ?? []).filter { $0.id != p.id } + [PluginItem(id: p.id, code: p.id.hasPrefix("my-") ? p.code : nil)]) }
    private func check(_ c: String) {
        note = nil
        if c.utf16.count > 50000 { note = L("That plugin is too large") }
        else if let p = Plugins.header(c) { asking = p }
        else { note = L("That is not a Bearing plugin: the first line should be its header") }
    }
}

private struct PluginFrame: View {
    var p: PluginInfo, saved: String?
    @State private var height: CGFloat = 60
    @State private var toast: String?
    @State private var store = Store.shared
    @Environment(\.self) private var env
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            PluginWeb(p: p, saved: saved, seen: Plugins.view(store.data, p.access), vars: vars, height: $height, toast: $toast).frame(height: height)
            if let toast { Text(verbatim: toast).font(.app(.caption)).foregroundStyle(.secondary).task(id: toast) { try? await Task.sleep(for: .seconds(4)); if !Task.isCancelled { self.toast = nil } } }
        }
    }
    private var vars: [String: String] {
        func css(_ c: Color) -> String { let r = c.resolve(in: env); func n(_ x: Float) -> Int { Int((max(0, min(1, x)) * 255).rounded()) }; return "rgba(\(n(r.red)),\(n(r.green)),\(n(r.blue)),\(r.opacity))" }
        return ["--bg": css(Color.chrome), "--ink": css(Color.text ?? Color.primary), "--mute": css((Color.text ?? Color.primary).opacity(0.6)), "--line": css(Color.primary.opacity(0.12)), "--brand": css(Color.brand), "--soft": css(Color.brandSoft)]
    }
}

#if os(macOS)
private typealias WebHost = NSViewRepresentable
/// Lets the page around it scroll.
private final class PlainWeb: WKWebView { override func scrollWheel(with e: NSEvent) { nextResponder?.scrollWheel(with: e) } }
#else
private typealias WebHost = UIViewRepresentable
private typealias PlainWeb = WKWebView
#endif

private struct PluginWeb: WebHost {
    var p: PluginInfo, saved: String?, seen: String, vars: [String: String]
    @Binding var height: CGFloat
    @Binding var toast: String?
    func makeCoordinator() -> Host { Host(self) }
    @MainActor private func make(_ c: Context) -> PlainWeb {
        let f = WKWebViewConfiguration(); f.websiteDataStore = .nonPersistent(); f.userContentController.add(Weak(c.coordinator), name: "bearing")
        let w = PlainWeb(frame: .zero, configuration: f); w.navigationDelegate = c.coordinator; c.coordinator.web = w
        #if os(macOS)
        w.setValue(false, forKey: "drawsBackground")
        #else
        w.isOpaque = false; w.backgroundColor = .clear; w.scrollView.isScrollEnabled = false
        #endif
        w.loadHTMLString(Script.source("plugin", "html"), baseURL: nil); return w
    }
    @MainActor private func update(_ c: Context) { c.coordinator.v = self; c.coordinator.refresh() }
    #if os(macOS)
    func makeNSView(context: Context) -> PlainWeb { make(context) }
    func updateNSView(_ w: PlainWeb, context: Context) { update(context) }
    #else
    func makeUIView(context: Context) -> PlainWeb { make(context) }
    func updateUIView(_ w: PlainWeb, context: Context) { update(context) }
    #endif

    /// The content controller keeps its handler alive, so it gets this instead of the host.
    final class Weak: NSObject, WKScriptMessageHandler {
        weak var h: Host?; init(_ h: Host) { self.h = h }
        func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { if let s = m.body as? String { h?.got(s) } }
    }
    @MainActor final class Host: NSObject, WKNavigationDelegate {
        var v: PluginWeb, left = 200, sent: String?, loaded = false
        weak var web: WKWebView?
        init(_ v: PluginWeb) { self.v = v }
        // Only Bearing's own page loads: a plugin can't leave for a site and take data with it.
        func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction) async -> WKNavigationActionPolicy { !loaded && a.request.url?.absoluteString == "about:blank" ? .allow : .cancel }
        func webView(_ w: WKWebView, didFinish n: WKNavigation!) {
            guard !loaded else { return }; loaded = true; sent = v.seen
            w.callAsyncJavaScript("""
            const c = new MessageChannel(); window.bearingPort = c.port1
            c.port1.onmessage = e => webkit.messageHandlers.bearing.postMessage(JSON.stringify(e.data))
            let s = null; try { s = JSON.parse(store) } catch {}
            window.postMessage({ code, view: JSON.parse(view), vars, store: s }, '*', [c.port2])
            """, arguments: ["code": v.p.code, "view": v.seen, "vars": v.vars, "store": v.saved ?? "null"], in: nil, in: .page)
        }
        func refresh() { if loaded, v.seen != sent { sent = v.seen; post("{ view: JSON.parse(x) }", v.seen) } }
        private func post(_ shape: String, _ x: String) { web?.callAsyncJavaScript("window.bearingPort.postMessage(\(shape))", arguments: ["x": x], in: nil, in: .page) }
        func got(_ s: String) {
            struct M: Decodable { var height: Double?, id: Int?, method: String? }
            guard let m = try? JSONDecoder().decode(M.self, from: Data(s.utf8)) else { return }
            if let h = m.height { v.height = min(700, max(40, h.rounded(.up))); return }
            guard let id = m.id else { return }
            var wrong: String?
            if m.method == "toast" { struct T: Decodable { var arg: String }; v.toast = (try? JSONDecoder().decode(T.self, from: Data(s.utf8))).map { String($0.arg.prefix(120)) } }
            else { wrong = Plugins.handle(v.p, s, left: &left, in: .shared) }
            post(wrong == nil ? "{ id: \(id), result: true }" : "{ id: \(id), error: x }", wrong ?? "")
        }
    }
}
