import WatchConnectivity

/// Sends the widget snapshot to the watch and takes its start/stop taps.
final class WatchLink: NSObject, WCSessionDelegate {
    static let shared = WatchLink()
    func start() { if WCSession.isSupported() { WCSession.default.delegate = self; WCSession.default.activate() } }
    func send(_ s: WidgetSnap) {
        guard WCSession.default.activationState == .activated, WCSession.default.isWatchAppInstalled, let d = try? JSONEncoder().encode(s) else { return }
        try? WCSession.default.updateApplicationContext(["snap": d])
    }
    func session(_ s: WCSession, activationDidCompleteWith st: WCSessionActivationState, error: Error?) {}
    func sessionDidBecomeInactive(_ s: WCSession) {}
    func sessionDidDeactivate(_ s: WCSession) { s.activate() }
    func session(_ s: WCSession, didReceiveUserInfo m: [String: Any]) { handle(m) }
    func session(_ s: WCSession, didReceiveMessage m: [String: Any]) { handle(m) }
    private func handle(_ m: [String: Any]) {
        Task { @MainActor in
            switch m["cmd"] as? String {
            case "start": Focus.shared.begin(title: "")
            case "five": Focus.shared.begin(title: Store.shared.oneThing?.title ?? "", task: Store.shared.oneThing?.taskID, minutes: 5, warmUp: true)
            case "one": Store.shared.finishOneThing()
            case "setOne": Store.shared.setOneThing(m["text"] as? String ?? "")
            case "add": Store.shared.quickAdd(m["text"] as? String ?? "", as: .task)
            case "done": if let t = Store.shared.data.tasks.first(where: { !$0.done && $0.title == m["text"] as? String }) { Store.shared.toggleDone(t) }
            case "stop": Focus.shared.requestStop()
            default: break
            }
        }
    }
}
