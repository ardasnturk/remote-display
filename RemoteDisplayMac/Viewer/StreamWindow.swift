import SwiftUI
import RemoteDisplayClient
import RemoteDisplayKit

/// One window or display of another Mac, in a window of its own.
struct StreamWindow: View {
    @Environment(DisplayModel.self) private var model
    let target: StreamTarget
    @State private var controller: StreamController?
    @AppStorage(ConnectionInfoView.key) private var showsConnection = false

    var body: some View {
        ZStack {
            Color.black
            if let controller {
                MacStreamRepresentable(controller: controller, model: model)
                if showsConnection {
                    ConnectionInfoView(model: model, controller: controller)
                        .padding(12)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                }
                overlay(controller)
            }
        }
        .frame(minWidth: 320, minHeight: 200)
        .navigationTitle(controller?.title ?? "")
        .toolbar {
            Toggle(isOn: $showsConnection) { Label("Connection Info", systemImage: "waveform.path.ecg") }
        }
        .onAppear {
            if controller == nil { controller = StreamController(target: target, model: model) }
        }
        .onDisappear { controller?.close() }
    }

    @ViewBuilder
    private func overlay(_ controller: StreamController) -> some View {
        switch controller.state {
        case .opening:
            ProgressView().controlSize(.large).tint(.white)
        case .live:
            if !controller.showsPicture { ProgressView().controlSize(.large).tint(.white) }
        case .ended(let message):
            // The last picture stays behind the message, dimmed so it doesn't look live.
            Color.black.opacity(0.6)
            VStack(spacing: 14) {
                Text(message)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 360)
                Button("Reconnect") {
                    Task {
                        await model.reconnect()
                        await controller.open()
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(24)
        }
    }
}
