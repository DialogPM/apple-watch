import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        switch model.phase {
        case .starting:
            ProgressView()
        case .failed(let message):
            ScrollView {
                VStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle").font(.title2).foregroundStyle(.yellow)
                    Text(message).font(.footnote).multilineTextAlignment(.center)
                    Button("Try again") { Task { await model.start() } }
                }
            }
        case .unlinked:
            VStack(spacing: 10) {
                Text("Dialog").font(.headline)
                Text("Link this watch to your account from the phone.").font(.footnote).multilineTextAlignment(.center).foregroundStyle(.secondary)
                Button("Show code") { Task { await model.link() } }.buttonStyle(.borderedProminent)
            }
        case .linking(let qr):
            // The code alone on white, below the clock: a tap goes back.
            ZStack {
                Color.white.ignoresSafeArea()
                QRCodeView(modules: qr)
            }
            .onTapGesture { Task { await model.cancelLink() } }
        case .linked(let number, let deviceId):
            VStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill").font(.title).foregroundStyle(.green)
                Text("Linked").font(.headline)
                Text(number).font(.footnote)
                Text("Device \(deviceId)").font(.caption2).foregroundStyle(.secondary)
                if !model.connection.isEmpty {
                    Text(model.connection).font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// A QR code drawn module by module, with its quiet zone.
struct QRCodeView: View {
    let modules: [[Bool]]

    @Environment(\.displayScale) private var scale

    var body: some View {
        Canvas { context, size in
            let n = modules.count
            guard n > 0 else { return }
            let quiet = 2
            // Whole pixels per module, so the edges stay sharp for the camera.
            let cell = floor(min(size.width, size.height) * scale / CGFloat(n + quiet * 2)) / scale
            let side = cell * CGFloat(n)
            let origin = CGPoint(x: (size.width - side) / 2, y: (size.height - side) / 2)
            var path = Path()
            for (y, row) in modules.enumerated() {
                for (x, dark) in row.enumerated() where dark {
                    path.addRect(CGRect(x: origin.x + CGFloat(x) * cell, y: origin.y + CGFloat(y) * cell, width: cell, height: cell))
                }
            }
            context.fill(path, with: .color(.black))
        }
    }
}
