import SwiftUI
import EventKit

// Brings open tasks in from other trackers, one way, when asked. Keys stay in this device's Keychain, never in the synced document.

struct Outside: Hashable { var title: String, url: String, due: Date? = nil, notes = "" }

enum Outsider: String, CaseIterable, Identifiable {
    case github = "GitHub", gitlab = "GitLab", gitea = "Gitea", linear = "Linear", jira = "Jira", trello = "Trello", clickup = "ClickUp", asana = "Asana", monday = "monday.com",
         notion = "Notion", redmine = "Redmine", openproject = "OpenProject", azure = "Azure DevOps", deck = "Nextcloud Deck", fathom = "Fathom"
    var id: String { rawValue }
    /// What to ask for besides the key: (stored name, label).
    var fields: [(String, String)] { switch self {
        case .gitlab, .gitea, .redmine, .openproject: [("host", "Server address")]
        case .jira: [("host", "Site address, like name.atlassian.net"), ("user", "Account email")]
        case .trello: [("user", "API key")]
        case .monday: [("id", "Board ID")]
        case .notion: [("id", "Database ID")]
        case .azure: [("user", "Organization"), ("id", "Project")]
        case .deck: [("host", "Server address"), ("user", "Username"), ("id", "Board ID")]
        default: [] } }
    var key: String { switch self { case .trello: "Token"; case .deck: "App password"; case .azure, .github, .gitlab, .asana, .clickup: "Personal access token"; case .notion: "Integration secret"; default: "API key" } }
    var saved: [String: String] {
        get { (try? JSONDecoder().decode([String: String].self, from: Data(Keychain.get("tracker." + rawValue).utf8))) ?? [:] }
        nonmutating set { Keychain.set("tracker." + rawValue, newValue.isEmpty ? "" : String(decoding: (try? JSONEncoder().encode(newValue)) ?? Data(), as: UTF8.self)) }
    }
    static func host(_ s: String) -> String {
        var h = s.trimmingCharacters(in: .whitespaces); while h.hasSuffix("/") { h.removeLast() }
        return h.contains("://") ? h : "https://" + h
    }
    private static func basic(_ u: String, _ p: String) -> String { "Basic " + Data("\(u):\(p)".utf8).base64EncodedString() }
    func headers(_ v: [String: String]) -> [String: String] {
        let k = v["key"] ?? "", u = v["user"] ?? ""
        return switch self {
        case .github, .asana: ["Authorization": "Bearer " + k]
        case .gitlab: ["PRIVATE-TOKEN": k]
        case .gitea: ["Authorization": "token " + k]
        case .linear, .clickup, .monday: ["Authorization": k]
        case .jira: ["Authorization": Self.basic(u, k)]
        case .trello: ["Authorization": "OAuth oauth_consumer_key=\"\(u)\", oauth_token=\"\(k)\""]
        case .notion: ["Authorization": "Bearer " + k, "Notion-Version": "2022-06-28"]
        case .redmine: ["X-Redmine-API-Key": k]
        case .openproject: ["Authorization": Self.basic("apikey", k)]
        case .azure: ["Authorization": Self.basic("", k)]
        case .deck: ["Authorization": Self.basic(u, k), "OCS-APIRequest": "true"]
        case .fathom: ["X-Api-Key": k]
        }
    }
    @discardableResult func call(_ url: String, _ v: [String: String], query: [String: String] = [:], body: Any? = nil) async throws -> Any {
        guard var c = URLComponents(string: url), c.scheme == "https", c.host?.isEmpty == false else { throw Oops("That address isn't a valid https address.") }
        if !query.isEmpty { c.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) } }
        var r = URLRequest(url: c.url!, timeoutInterval: 30); r.setValue("Bearing", forHTTPHeaderField: "User-Agent"); r.setValue("application/json", forHTTPHeaderField: "Accept")
        for (k, x) in headers(v) { r.setValue(x, forHTTPHeaderField: k) }
        if let body { r.httpMethod = "POST"; r.httpBody = try JSONSerialization.data(withJSONObject: body); r.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let (d, res) = try await URLSession.shared.data(for: r), code = (res as? HTTPURLResponse)?.statusCode ?? 0
        guard 200..<300 ~= code else { throw Oops(code == 401 || code == 403 ? "\(rawValue) refused the key. Check it and what it may read." : "\(rawValue) answered with error \(code).") }
        return d.isEmpty ? [:] : try JSONSerialization.jsonObject(with: d, options: .fragmentsAllowed)
    }
    /// Open work assigned to you (monday.com, Notion and Deck: everything open on that board). First 100 or so.
    // ponytail: one page per import; follow each service's paging if someone has more open than that
    func fetch(_ v: [String: String]) async throws -> [Outside] {
        let h = Self.host(v["host"] ?? ""), id = (v["id"] ?? "").addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(.init(charactersIn: "-_"))) ?? ""
        let j: Any
        switch self {
        case .github: j = try await call("https://api.github.com/issues", v, query: ["filter": "assigned", "state": "open", "per_page": "100"])
        case .gitlab: j = try await call(h + "/api/v4/issues", v, query: ["scope": "assigned_to_me", "state": "opened", "per_page": "100"])
        case .gitea: j = try await call(h + "/api/v1/repos/issues/search", v, query: ["assigned": "true", "state": "open", "type": "issues", "limit": "50"])
        case .linear: j = try await call("https://api.linear.app/graphql", v, body: ["query": "{ viewer { assignedIssues(first: 100, filter: { state: { type: { nin: [\"completed\", \"canceled\"] } } }) { nodes { title url dueDate } } } }"])
        case .jira: j = try await call(h + "/rest/api/3/search/jql", v, query: ["jql": "assignee = currentUser() AND statusCategory != Done", "fields": "summary,duedate", "maxResults": "100"])
        case .trello: j = try await call("https://api.trello.com/1/members/me/cards", v, query: ["filter": "visible", "fields": "name,due,dueComplete,url,desc"])
        case .clickup:
            let me = try await call("https://api.clickup.com/api/v2/user", v), teams = try await call("https://api.clickup.com/api/v2/team", v)
            guard let uid = Self.at(me, "user", "id") as? Int else { throw Oops("ClickUp didn't say who you are.") }
            var all: [Any] = []
            for t in Self.at(teams, "teams") as? [[String: Any]] ?? [] {
                guard let tid = t["id"] as? String else { continue }
                all += Self.at(try await call("https://api.clickup.com/api/v2/team/\(tid)/task", v, query: ["assignees[]": "\(uid)", "subtasks": "true"]), "tasks") as? [Any] ?? []
            }
            j = ["tasks": all]
        case .asana:
            let me = try await call("https://app.asana.com/api/1.0/users/me", v); var all: [Any] = []
            for w in Self.at(me, "data", "workspaces") as? [[String: Any]] ?? [] {
                all += Self.at(try await call("https://app.asana.com/api/1.0/tasks", v, query: ["assignee": "me", "workspace": w["gid"] as? String ?? "", "completed_since": "now", "limit": "100", "opt_fields": "name,due_on,permalink_url,notes"]), "data") as? [Any] ?? []
            }
            j = ["data": all]
        case .monday:
            guard let n = Int(v["id"] ?? "") else { throw Oops("The board ID is the number in the board's address.") }
            j = try await call("https://api.monday.com/v2", v, body: ["query": "{ boards(ids: [\(n)]) { items_page(limit: 100) { items { name url column_values { type text } } } } }"])
        case .notion: j = try await call("https://api.notion.com/v1/databases/\(id)/query", v, body: ["page_size": 100])
        case .redmine: j = try await call(h + "/issues.json", v, query: ["assigned_to_id": "me", "status_id": "open", "limit": "100"])
        case .openproject: j = try await call(h + "/api/v3/work_packages", v, query: ["pageSize": "100", "filters": #"[{"assignee":{"operator":"=","values":["me"]}},{"status":{"operator":"o","values":[]}}]"#])
        case .azure:
            let base = "https://dev.azure.com/" + (v["user"] ?? "").addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(.init(charactersIn: "-_")))! + "/" + (v["id"] ?? "").addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
            let q = try await call(base + "/_apis/wit/wiql?api-version=7.0", v, body: ["query": "SELECT [System.Id] FROM WorkItems WHERE [System.TeamProject] = @project AND [System.AssignedTo] = @me AND [System.State] NOT IN ('Closed','Done','Removed','Resolved') ORDER BY [System.ChangedDate] DESC"])
            let ids = (Self.at(q, "workItems") as? [[String: Any]] ?? []).prefix(100).compactMap { $0["id"] as? Int }
            if ids.isEmpty { return [] }
            j = ["base": base, "value": Self.at(try await call(base + "/_apis/wit/workitems", v, query: ["ids": ids.map(String.init).joined(separator: ","), "fields": "System.Title,Microsoft.VSTS.Scheduling.DueDate", "api-version": "7.0"]), "value") ?? []]
        case .deck: j = try await call(h + "/index.php/apps/deck/api/v1.0/boards/\(id)/stacks", v)
        case .fathom: j = try await call("https://api.fathom.ai/external/v1/meetings", v, query: ["include_action_items": "true"])
        }
        return parse(j, v)
    }
    static func at(_ j: Any, _ path: String...) -> Any? { path.reduce(j as Any?) { ($0 as? [String: Any])?[$1] } }
    static func date(_ s: Any?) -> Date? {
        guard let s = s as? String, s.count >= 10 else { return nil }
        let p = s.prefix(10).split(separator: "-").compactMap { Int($0) }; guard p.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))   // the written day, not shifted by time zone
    }
    /// The service's reply as tasks. No network, so the self-test covers it.
    func parse(_ j: Any, _ v: [String: String]) -> [Outside] {
        typealias O = [String: Any]
        func list(_ x: Any?) -> [O] { x as? [O] ?? [] }
        func s(_ x: Any?) -> String { x as? String ?? "" }
        let h = Self.host(v["host"] ?? "")
        let out: [Outside] = switch self {
        case .github: list(j).map { Outside(title: s($0["title"]), url: s($0["html_url"])) }
        case .gitlab: list(j).map { Outside(title: s($0["title"]), url: s($0["web_url"]), due: Self.date($0["due_date"])) }
        case .gitea: list(j).map { Outside(title: s($0["title"]), url: s($0["html_url"]), due: Self.date($0["due_date"])) }
        case .linear: list((Self.at(j, "data", "viewer", "assignedIssues", "nodes"))).map { Outside(title: s($0["title"]), url: s($0["url"]), due: Self.date($0["dueDate"])) }
        case .jira: list(Self.at(j, "issues")).map { Outside(title: s(Self.at($0, "fields", "summary")), url: "\(h)/browse/\(s($0["key"]))", due: Self.date(Self.at($0, "fields", "duedate"))) }
        case .trello: list(j).filter { $0["dueComplete"] as? Bool != true }.map { Outside(title: s($0["name"]), url: s($0["url"]), due: Self.date($0["due"]), notes: s($0["desc"])) }
        case .clickup: list(Self.at(j, "tasks")).map { Outside(title: s($0["name"]), url: s($0["url"]), due: Double(s($0["due_date"])).map { Date(timeIntervalSince1970: $0 / 1000).startOfDay }) }
        case .asana: list(Self.at(j, "data")).map { Outside(title: s($0["name"]), url: s($0["permalink_url"]), due: Self.date($0["due_on"]), notes: s($0["notes"])) }
        case .monday: list(Self.at(j, "data", "boards")).flatMap { list(Self.at($0, "items_page", "items")) }.compactMap { i in
            let c = list(i["column_values"]); if c.contains(where: { s($0["type"]) == "status" && s($0["text"]).lowercased() == "done" }) { return nil }
            return Outside(title: s(i["name"]), url: s(i["url"]), due: Self.date(c.first { s($0["type"]) == "date" }?["text"])) }
        case .notion: list(Self.at(j, "results")).compactMap { r in
            let p = (r["properties"] as? O ?? [:]).values.compactMap { $0 as? O }
            if p.contains(where: { s(Self.at($0, "status", "name")).lowercased() == "done" || $0["checkbox"] as? Bool == true }) { return nil }
            return Outside(title: list(p.first { s($0["type"]) == "title" }?["title"]).map { s($0["plain_text"]) }.joined(), url: s(r["url"]), due: p.lazy.compactMap { Self.date(Self.at($0, "date", "start")) }.first) }
        case .redmine: list(Self.at(j, "issues")).map { Outside(title: s($0["subject"]), url: "\(h)/issues/\($0["id"] as? Int ?? 0)", due: Self.date($0["due_date"])) }
        case .openproject: list(Self.at(j, "_embedded", "elements")).map { Outside(title: s($0["subject"]), url: "\(h)/work_packages/\($0["id"] as? Int ?? 0)", due: Self.date($0["dueDate"])) }
        case .azure: list(Self.at(j, "value")).map { Outside(title: s(Self.at($0, "fields", "System.Title")), url: "\(s(Self.at(j, "base")))/_workitems/edit/\($0["id"] as? Int ?? 0)", due: Self.date(Self.at($0, "fields", "Microsoft.VSTS.Scheduling.DueDate"))) }
        case .deck: list(j).flatMap { list($0["cards"]) }.filter { !($0["done"] is String) && $0["archived"] as? Bool != true }.map { Outside(title: s($0["title"]), url: "\(h)/index.php/apps/deck/board/\(v["id"] ?? "")/card/\($0["id"] as? Int ?? 0)", due: Self.date($0["duedate"]), notes: s($0["description"])) }
        case .fathom: list(Self.at(j, "items")).flatMap { m in list(m["action_items"]).filter { $0["completed"] as? Bool != true }.map { Outside(title: s($0["description"]), url: s($0["recording_playback_url"]).isEmpty ? s(m["url"]) + "#" + s($0["description"]) : s($0["recording_playback_url"]), notes: "From " + s(m["title"])) } }
        }
        return out.filter { !$0.title.isEmpty }
    }

    // MARK: Work logs
    /// The call that adds time to the issue behind this link, or nil if this service or link can't take it.
    func worklog(_ link: String, seconds: Int, title: String, at now: Date = Date(), _ v: [String: String]) -> (url: String, body: [String: Any])? {
        let h = Self.host(v["host"] ?? ""); guard v["key"] != nil, link.hasPrefix(h + "/"), let p = URL(string: link)?.pathComponents.filter({ $0 != "/" }), let last = p.last else { return nil }
        let m = max(1, seconds / 60)
        switch self {
        case .jira where p.first == "browse":
            let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSSZ"
            return ("\(h)/rest/api/3/issue/\(last)/worklog", ["timeSpentSeconds": m * 60, "started": f.string(from: now)])
        case .gitlab:
            guard let i = p.firstIndex(of: "-"), Int(last) != nil else { return nil }
            let proj = p[..<i].joined(separator: "/").addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(.init(charactersIn: "-_.")))!
            return ("\(h)/api/v4/projects/\(proj)/issues/\(last)/add_spent_time", ["duration": "\(m)m"])
        case .gitea where p.count == 4 && Int(last) != nil: return ("\(h)/api/v1/repos/\(p[0])/\(p[1])/issues/\(last)/times", ["time": m * 60])
        case .redmine where p.first == "issues": return ("\(h)/time_entries.json", ["time_entry": ["issue_id": Int(last) ?? 0, "hours": (Double(m) / 60 * 100).rounded() / 100, "comments": title]])
        default: return nil
        }
    }
    static func logTarget(_ t: TaskItem) -> (Outsider, String)? {
        for k in [Outsider.jira, .gitlab, .gitea, .redmine] { let v = k.saved; if let l = t.resources?.first(where: { k.worklog($0, seconds: 60, title: "", v) != nil }) { return (k, l) } }
        return nil
    }
}
struct Oops: LocalizedError { var errorDescription: String?; init(_ s: String) { errorDescription = s } }

extension Store {
    /// Adds what isn't here yet; an item is known by its link. Returns how many were new.
    func bringIn(_ items: [Outside]) -> Int {
        var have = Set(data.tasks.flatMap { $0.resources ?? [] }), n = 0
        for i in items where !i.url.isEmpty && have.insert(i.url).inserted {
            var t = TaskItem(title: i.title); t.notes = i.notes; t.due = i.due; t.resources = [i.url]; data.link(&t); data.tasks.append(t); n += 1
        }
        return n
    }
    /// Focus time on a task that hasn't been sent to its tracker yet.
    func unlogged(_ t: TaskItem) -> Int { Int(data.sessions.filter { $0.taskID == t.id }.reduce(0) { $0 + $1.seconds }) - (t.logged ?? 0) }
}

// MARK: - Slack status

@MainActor enum Slack {
    /// Shows "Focusing" with an end time while a session runs, and clears it after. Needs a user token with users.profile:write.
    static func focus(_ f: Focus?) {
        let k = Keychain.get("slack"); guard !Store.isTesting, !k.isEmpty else { return }
        let end = f.map { $0.mode == .stopwatch ? 0 : Int(Date().timeIntervalSince1970 + $0.phaseLeft * ($0.mode == .pomodoro ? Double(Store.shared.data.prefs.cycles) * 1.2 : 1)) } ?? 0
        Task { try? await send(k, ["status_text": f == nil ? "" : "Focusing", "status_emoji": f == nil ? "" : ":dart:", "status_expiration": end]) }
    }
    static func send(_ key: String, _ profile: [String: Any]) async throws {
        var r = URLRequest(url: URL(string: "https://slack.com/api/users.profile.set")!, timeoutInterval: 15); r.httpMethod = "POST"
        r.setValue("Bearer " + key, forHTTPHeaderField: "Authorization"); r.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        r.httpBody = try JSONSerialization.data(withJSONObject: ["profile": profile])
        let j = try JSONSerialization.jsonObject(with: try await URLSession.shared.data(for: r).0) as? [String: Any]
        if j?["ok"] as? Bool != true { throw Oops("Slack said: \(j?["error"] as? String ?? "no answer")") }
    }
}

// MARK: - Settings

struct AppsSettings: View {
    @State private var kind = Outsider.github
    @State private var v: [String: String] = [:]
    @State private var busy = false
    @State private var note: String?
    @State private var slack = Keychain.get("slack")
    var body: some View {
        Section {
            Dropdown("Service", selection: $kind, options: Outsider.allCases.map { Opt($0.rawValue, $0) })
            ForEach(kind.fields, id: \.0) { f in TextField(f.1, text: bind(f.0)).autocorrectionDisabled() }
            SecureField(kind.key, text: bind("key"))
            HStack {
                Button(busy ? "Importing…" : "Import open tasks") { run { try await kind.fetch(v) } }.disabled(busy || (v["key"] ?? "").isEmpty || kind.fields.contains { (v[$0.0] ?? "").isEmpty })
                if !kind.saved.isEmpty { Button("Forget") { kind.saved = [:]; v = [:]; note = nil } }
            }
            if let note { Text(note).font(.app(.caption)).foregroundStyle(.secondary) }
        } header: { Text("Import tasks") } footer: {
            Text("Import again any time; tasks you already have are skipped. Focus time can go back to Jira, GitLab, Gitea and Redmine from the task itself. Keys stay in this device's Keychain.").font(.app(.caption)).foregroundStyle(.secondary)
        }.onChange(of: kind, initial: true) { v = kind.saved; note = nil }
        Section { Button("Import from Apple Reminders") { run(save: false) { try await Self.reminders() } }.disabled(busy) }
        Section {
            SecureField("Slack user token", text: $slack)
            Button("Save") {
                let k = slack.trimmingCharacters(in: .whitespaces); Keychain.set("slack", k); if k.isEmpty { note = "Slack is off."; return }
                Task { do { try await Slack.send(k, ["status_text": "", "status_emoji": ""]); note = "Slack is connected." } catch { note = error.localizedDescription } }
            }
        } header: { Text("Slack") } footer: { Text("Shows “Focusing” as your status during a session. Needs a token with users.profile:write from an app in your own workspace. Saving clears your current status once, as a test.").font(.app(.caption)).foregroundStyle(.secondary) }
    }
    private func bind(_ k: String) -> Binding<String> { Binding(get: { v[k] ?? "" }, set: { v[k] = $0 }) }
    private func run(save: Bool = true, _ get: @escaping () async throws -> [Outside]) {
        busy = true; note = nil; let k = kind, keep = v
        Task {
            do { let got = try await get(); if save { k.saved = keep }; let n = Store.shared.bringIn(got); note = "\(n) new of \(got.count) open." } catch { note = error.localizedDescription }
            busy = false
        }
    }
    static func reminders() async throws -> [Outside] {
        let ek = EKEventStore(); guard try await ek.requestFullAccessToReminders() else { throw Oops("Allow Bearing under Reminders in the system's privacy settings.") }
        let p = ek.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        return await withCheckedContinuation { c in
            ek.fetchReminders(matching: p) { rs in
                c.resume(returning: (rs ?? []).map { Outside(title: $0.title ?? "", url: "x-apple-reminderkit://REMCDReminder/\($0.calendarItemIdentifier)", due: $0.dueDateComponents.flatMap(Calendar.current.date(from:)), notes: $0.notes ?? "") })
            }
        }
    }
}
