import Foundation

/// The Dialog core (watch/core): the same commands and events as the other apps, as JSON.
final class Core {
    static let shared = Core()

    /// The built-in server.
    static let defaultServer = "https://chat.dialog.pm"

    struct Failure: LocalizedError {
        /// "<code>: <message>", as the core gives it.
        let text: String
        var code: String { text.split(separator: ":").first.map(String.init) ?? text }
        var errorDescription: String? { text }
    }

    /// Core events by name; the payload is the JSON of the event.
    static let eventNotification = Notification.Name("DialogCoreEvent")

    private(set) var started = false

    /// Starts the core in the app's private folder. Safe to call again.
    func start() -> Bool {
        if started { return true }
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("dialog", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let code = dialog_start(dir.path, Core.defaultServer) { json in
            guard let json, let data = String(cString: json).data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let name = obj["event"] as? String else { return }
            let payload = obj["payload"] ?? NSNull()
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: Core.eventNotification, object: nil, userInfo: ["event": name, "payload": payload])
            }
        }
        started = code == 0
        return started
    }

    /// Runs one command and returns its JSON result (a dictionary, array, string, number or NSNull).
    func invoke(_ cmd: String, _ req: [String: Any]? = nil) async throws -> Any {
        let reqJson: String? = try req.map { String(decoding: try JSONSerialization.data(withJSONObject: $0), as: UTF8.self) }
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Any, Error>) in
            let box = Unmanaged.passRetained(Box(cont))
            dialog_invoke(cmd, reqJson, box.toOpaque()) { ctx, ok, text in
                guard let ctx else { return }
                let cont = Unmanaged<Box>.fromOpaque(ctx).takeRetainedValue().cont
                let s = text.map { String(cString: $0) } ?? ""
                if ok {
                    let value = (try? JSONSerialization.jsonObject(with: Data(s.utf8), options: [.fragmentsAllowed])) ?? NSNull()
                    cont.resume(returning: value)
                } else {
                    cont.resume(throwing: Failure(text: s))
                }
            }
        }
    }

    /// The modules of the QR code of `text`, row by row (true = dark).
    func qr(_ text: String) -> [[Bool]] {
        guard let raw = dialog_qr(text) else { return [] }
        defer { dialog_string_free(raw) }
        return String(cString: raw).split(separator: "\n").map { $0.map { $0 == "1" } }
    }

    private final class Box {
        let cont: CheckedContinuation<Any, Error>
        init(_ cont: CheckedContinuation<Any, Error>) { self.cont = cont }
    }
}
