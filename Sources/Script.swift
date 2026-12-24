import JavaScriptCore
import SwiftUI

/// The parts Bearing shares with its web app: web/app/trackers.js, themes.js, plugins and words, bundled as they are.
@MainActor enum Script {
    nonisolated static func source(_ name: String, _ ext: String = "js") -> String {
        guard let u = Bundle.main.url(forResource: name, withExtension: ext) else { return "" }
        return (try? String(contentsOf: u, encoding: .utf8)) ?? ""
    }
    struct Reply { var status: Int, text: String }
    /// Swapped out by the self-test, which never touches the network.
    static var fetch: ([String: Any]) async throws -> Reply = { r in
        guard let u = URL(string: r["url"] as? String ?? ""), u.scheme == "https" else { throw Oops("Bearing only connects over https.") }
        var q = URLRequest(url: u, timeoutInterval: 25); q.httpMethod = r["method"] as? String ?? "GET"
        for (k, v) in r["headers"] as? [String: String] ?? [:] { q.setValue(v, forHTTPHeaderField: k) }
        q.httpBody = (r["body"] as? String).map { Data($0.utf8) }
        let (d, a) = try await URLSession.shared.data(for: q, delegate: Stay())
        return Reply(status: (a as? HTTPURLResponse)?.statusCode ?? 0, text: String(decoding: d, as: UTF8.self))
    }
    /// Never follows a redirect, so a key can't be carried to another server.
    private final class Stay: NSObject, URLSessionTaskDelegate {
        func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest: URLRequest) async -> URLRequest? { nil }
    }
    private static let js: JSContext = {
        let c = JSContext()!
        let native: @convention(block) (String, JSValue, JSValue) -> Void = { json, ok, no in
            Task { @MainActor in
                do {
                    let r = try await fetch(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any] ?? [:])
                    ok.call(withArguments: [["status": r.status, "text": r.text]])
                } catch { no.call(withArguments: [error.localizedDescription]) }
            }
        }
        c.setObject(native, forKeyedSubscript: "native" as NSString)
        let plain = { (f: String) in source(f).replacingOccurrences(of: "(?m)^export ", with: "", options: .regularExpression) }
        c.evaluateScript(plain("trackers") + "\nconst coach = (() => {" + plain("coach") + "\nreturn { PERSONA, VISUALS, BRIEF, history, parts, pictures } })()\n" + """

        const http = r => new Promise((ok, no) => native(JSON.stringify(r), ok, m => no(Error(m))))
        const api = { services: () => services, microsoftStart: id => microsoftStart(http, id), microsoftDone: (id, d) => microsoftDone(http, id, d), dirty, logTarget,
          sync: (k, v, t, x) => sync(k, v, http, t, x), sendTime: (k, v, ref, s, t) => sendTime(k, v, http, ref, s, t),
          coachText: () => [coach.PERSONA, coach.VISUALS, coach.BRIEF], coachHistory: (d, z) => coach.history(JSON.parse(d), Date.now(), z), coachParts: coach.parts, coachPictures: coach.pictures }
        const start = (f, a, ok, no) => { (async () => api[f](...JSON.parse(a)))().then(r => ok(JSON.stringify(r ?? null)), e => no(String(e.message || e))) }
        const now = (f, a) => JSON.stringify(api[f](...JSON.parse(a)) ?? null)
        """)
        return c
    }()
    private static func pack(_ a: [Any]) throws -> String { String(decoding: try JSONSerialization.data(withJSONObject: a, options: .fragmentsAllowed), as: UTF8.self) }
    static func run<T: Decodable>(_ f: String, _ args: Any...) async throws -> T {
        let a = try pack(args)
        let s: String = try await withCheckedThrowingContinuation { k in
            let ok: @convention(block) (String) -> Void = { k.resume(returning: $0) }, no: @convention(block) (String) -> Void = { k.resume(throwing: Oops($0)) }
            js.evaluateScript("start")!.call(withArguments: [f, a, JSValue(object: ok, in: js)!, JSValue(object: no, in: js)!])
        }
        return try JSONDecoder().decode(T.self, from: Data(s.utf8))
    }
    /// For the few calls that answer straight away.
    static func now<T: Decodable>(_ f: String, _ args: Any...) -> T? {
        guard let a = try? pack(args), let s = js.evaluateScript("now")!.call(withArguments: [f, a])?.toString() else { return nil }
        return try? JSONDecoder().decode(T.self, from: Data(s.utf8))
    }
}

/// The interface language. The system picks the bundled .lproj from the app's own AppleLanguages setting when the app opens.
enum Lang {
    static let all = [("English", "en"), ("Español", "es"), ("Français", "fr"), ("Deutsch", "de"), ("हिन्दी", "hi")]
    /// What this run of the app is showing.
    static let shown = Bundle.main.preferredLocalizations.first ?? "en"
    static func use(_ l: String?) {
        let d = UserDefaults.standard; guard !Store.isTesting, d.string(forKey: "lang") != l else { return }
        d.set(l, forKey: "lang")
        if let l { d.set([l], forKey: "AppleLanguages") } else { d.removeObject(forKey: "AppleLanguages") }
    }
}
/// A text that reaches the screen through a plain String.
func L(_ s: String) -> String { NSLocalizedString(s, comment: "") }
