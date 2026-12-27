import SwiftUI
import RemoteDisplayClient
import RemoteDisplayKit

extension SystemAction {
    var title: String {
        switch self {
        case .lock: String(localized: "Lock Screen")
        case .sleep: String(localized: "Sleep")
        }
    }

    var symbol: String {
        switch self {
        case .lock: "lock.fill"
        case .sleep: "moon.fill"
        }
    }
}

extension View {
    /// Asks before `action` is done to the connected Mac. `done` runs once the Mac took it.
    func confirming(_ action: Binding<SystemAction?>, on model: DisplayModel, done: @escaping (SystemAction, PairedMac) -> Void) -> some View {
        modifier(ActionConfirmation(action: action, model: model, done: done))
    }
}

private struct ActionConfirmation: ViewModifier {
    @Binding var action: SystemAction?
    let model: DisplayModel
    let done: (SystemAction, PairedMac) -> Void
    @State private var failure: String?

    private var question: Text {
        let name = model.mac?.name ?? "Mac"
        return action == .sleep ? Text("Put \(name) to sleep?") : Text("Lock \(name)?")
    }

    func body(content: Content) -> some View {
        content
            .confirmationDialog(question, isPresented: Binding { action != nil } set: { if !$0 { action = nil } },
                                titleVisibility: .visible, presenting: action) { action in
                Button(action.title) { perform(action) }
            } message: { action in
                switch action {
                case .lock: Text("Its password is needed to use it again.")
                case .sleep: Text("The connection ends, and you can't wake it from here.")
                }
            }
            .alert(Text("The Mac Didn't Do That"), isPresented: Binding { failure != nil } set: { if !$0 { failure = nil } }) {
                Button("OK") {}
            } message: {
                Text(failure ?? "")
            }
    }

    private func perform(_ action: SystemAction) {
        guard let mac = model.mac else { return }
        Task {
            if await model.perform(action) { done(action, mac) } else { failure = model.lastError ?? "" }
        }
    }
}
