import SwiftUI

@main
struct DialogWatchApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView().environmentObject(model)
        }
    }
}

/// What the watch shows: nothing yet, the linking code, or the linked account.
@MainActor
final class AppModel: ObservableObject {
    enum Phase: Equatable {
        case starting
        case failed(String)
        /// No account on the watch: the user can start linking.
        case unlinked
        /// The code to scan with the phone.
        case linking(qr: [[Bool]])
        case linked(number: String, deviceId: Int)
    }

    @Published var phase: Phase = .starting
    /// "online", "connecting", ... as the core reports it.
    @Published var connection = ""

    private var events: NSObjectProtocol?

    init() {
        events = NotificationCenter.default.addObserver(forName: Core.eventNotification, object: nil, queue: .main) { [weak self] note in
            guard let name = note.userInfo?["event"] as? String else { return }
            let payload = note.userInfo?["payload"]
            Task { @MainActor in self?.onEvent(name, payload) }
        }
        Task { await start() }
    }

    private func onEvent(_ name: String, _ payload: Any?) {
        if name == "conn_state" || name == "connection" {
            if let s = payload as? String { connection = s }
            if let d = payload as? [String: Any], let s = d["state"] as? String { connection = s }
        }
    }

    func start() async {
        guard Core.shared.start() else {
            phase = .failed("The core could not start")
            return
        }
        await refresh()
    }

    func refresh() async {
        do {
            let state = try await Core.shared.invoke("get_state") as? [String: Any]
            if let account = state?["account"] as? [String: Any] {
                phase = .linked(number: account["number"] as? String ?? "", deviceId: account["device_id"] as? Int ?? 0)
            } else {
                phase = .unlinked
            }
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    /// Shows a code and waits until a device of the account approves it.
    func link() async {
        do {
            let name = WKInterfaceDevice.current().name
            let link = try await Core.shared.invoke("link_create", ["server_url": Core.defaultServer, "device_name": name.isEmpty ? "Apple Watch" : name]) as? String ?? ""
            phase = .linking(qr: Core.shared.qr(link))
            _ = try await Core.shared.invoke("link_wait")
            await refresh()
        } catch let e as Core.Failure where e.code == "gone" {
            phase = .unlinked
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    func cancelLink() async {
        _ = try? await Core.shared.invoke("link_cancel")
        phase = .unlinked
    }
}
