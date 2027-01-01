import Foundation

/// Keeps one copy of AppData in Firestore at users/{email}, signed in through Firebase Auth so firestore.rules
/// let each person reach only their own document.
// ponytail: whole-document last-writer-wins; move to per-field merge if edits collide.
@MainActor enum Sync {
    static var token: () async throws -> String = { try await firebase(GoogleCalendar.shared.bearer()) }
    static var ready: () -> Bool = { GoogleCalendar.shared.connected }
    private static let base = "https://firestore.googleapis.com/v1/projects/bearing-514007/databases/(default)/documents/users/"
    private static var pending: Task<Void, Never>?
    private static var applying = false
    private static var key = "", signedIn = (google: "", id: "")
    /// Time of the last local edit or the last copy taken from the cloud. 0 until this device has met the account's cloud copy.
    private static var stamp: Double {
        get { UserDefaults.standard.double(forKey: "sync.stamp") }
        set { UserDefaults.standard.set(newValue, forKey: "sync.stamp") }
    }
    private static var user: String { Store.shared.data.prefs.profile?.email ?? "" }

    /// Trades a Google access token for a Firebase ID token. Both last an hour and the ID token is newer, so a new Google token is the only reason to trade again.
    private static func firebase(_ google: String) async throws -> String {
        if signedIn.google == google { return signedIn.id }
        if key.isEmpty { key = field("key", try await URLSession.shared.data(from: URL(string: Web.url + "/api/connect")!).0) ?? "" }
        var r = URLRequest(url: URL(string: "https://identitytoolkit.googleapis.com/v1/accounts:signInWithIdp?key=\(key)")!)
        r.httpMethod = "POST"; r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try JSONSerialization.data(withJSONObject: ["postBody": "access_token=\(google)&providerId=google.com", "requestUri": "http://localhost", "returnSecureToken": true])
        guard let id = field("idToken", try await URLSession.shared.data(for: r).0) else { throw URLError(.userAuthenticationRequired) }
        signedIn = (google, id)
        return id
    }
    nonisolated static func field(_ name: String, _ d: Data) -> String? { ((try? JSONSerialization.jsonObject(with: d)) as? [String: Any])?[name] as? String }
    /// A different account signed in: its cloud copy wins over what is here, so a new device can't wipe it.
    static func joined() async { stamp = 0; await pull() }

    /// Called on every local edit; pushes at most every 30 seconds.
    static func changed() {
        guard !applying, !Store.isTesting else { return }
        if stamp > 0 { stamp = Date().timeIntervalSince1970 }
        guard pending == nil else { return }
        pending = Task { try? await Task.sleep(for: .seconds(30)); pending = nil; await push() }
    }
    /// Takes the cloud copy when it is newer than anything on this device.
    static func pull() async {
        guard !Store.isTesting, ready(), !user.isEmpty, let (d, code) = try? await request("GET") else { return }
        if code == 404 { stamp = Date().timeIntervalSince1970; await push(); return }
        guard code == 200, let (mod, json) = parse(d), mod > stamp,
              var remote = try? Store.decoder.decode(AppData.self, from: Data(json.utf8)) else { return }
        remote.prefs.profile = Store.shared.data.prefs.profile
        backup()
        applying = true; Store.shared.data = remote; applying = false
        stamp = mod
    }
    /// Keeps the first copy the cloud replaces each day, for a week, as before-sync-<weekday>.json next to data.json.
    private static func backup() {
        let u = Store.dir.appendingPathComponent("before-sync-\(Calendar.current.component(.weekday, from: Date())).json")
        let made = (try? FileManager.default.attributesOfItem(atPath: u.path))?[.modificationDate] as? Date
        if let made, Calendar.current.isDateInToday(made) { return }
        try? Store.encoder.encode(Store.shared.data).write(to: u, options: .atomic)
    }
    static func push() async {
        if stamp == 0 { await pull(); return }   // never write before reading what the account already has
        guard ready(), !user.isEmpty, let d = try? Store.encoder.encode(Store.shared.data) else { return }
        _ = try? await request("PATCH", ["fields": ["data": ["stringValue": String(decoding: d, as: UTF8.self)], "modified": ["doubleValue": stamp]]])
    }
    nonisolated static func parse(_ d: Data) -> (Double, String)? {
        guard let f = ((try? JSONSerialization.jsonObject(with: d)) as? [String: Any])?["fields"] as? [String: Any],
              let json = (f["data"] as? [String: Any])?["stringValue"] as? String,
              let m = f["modified"] as? [String: Any], let mod = m["doubleValue"] as? Double ?? (m["integerValue"] as? String).flatMap(Double.init) else { return nil }
        return (mod, json)
    }
    private static func request(_ method: String, _ body: [String: Any]? = nil) async throws -> (Data, Int) {
        var r = URLRequest(url: URL(string: base + (user.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""))!)
        r.httpMethod = method
        r.setValue("Bearer \(try await token())", forHTTPHeaderField: "Authorization")
        if let body { r.httpBody = try JSONSerialization.data(withJSONObject: body); r.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let (d, resp) = try await URLSession.shared.data(for: r)
        return (d, (resp as? HTTPURLResponse)?.statusCode ?? 0)
    }
}
