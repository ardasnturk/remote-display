#if os(iOS)
import LocalAuthentication
import Security
import SwiftUI
import RemoteDisplayKit

/// Passwords of Macs, for their lock screens. Each is readable only after Face ID or Touch ID, on this
/// device only, and is gone when the enrolled faces or fingers change.
struct MacPasswords: Sendable {
    let service: String

    enum Failure: Error { case cancelled, missing, unexpected(OSStatus) }

    init(store: PairingStore) { service = store.keychainService + ".unlock" }

    private func query(_ macId: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: macId]
    }

    func save(_ password: String, for macId: String) throws {
        delete(macId)
        guard let access = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, .biometryCurrentSet, nil) else {
            throw Failure.unexpected(errSecParam)
        }
        var item = query(macId)
        item[kSecAttrAccessControl as String] = access
        item[kSecValueData as String] = Data(password.utf8)
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw Failure.unexpected(status) }
    }

    /// Whether one is saved, without asking for a face or finger.
    func contains(_ macId: String) -> Bool {
        let context = LAContext()
        context.interactionNotAllowed = true
        var query = query(macId)
        query[kSecUseAuthenticationContext as String] = context
        let status = SecItemCopyMatching(query as CFDictionary, nil)
        return status == errSecSuccess || status == errSecInteractionNotAllowed
    }

    /// Asks for Face ID or Touch ID, so never on the main thread.
    func read(_ macId: String, reason: String) async throws -> String {
        try await Task.detached {
            let context = LAContext()
            context.localizedReason = reason
            var query = query(macId)
            query[kSecUseAuthenticationContext as String] = context
            query[kSecReturnData as String] = true
            var result: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &result)
            switch status {
            case errSecSuccess: break
            case errSecUserCanceled, errSecAuthFailed: throw Failure.cancelled
            case errSecItemNotFound: throw Failure.missing
            default: throw Failure.unexpected(status)
            }
            guard let data = result as? Data, let password = String(data: data, encoding: .utf8) else { throw Failure.missing }
            return password
        }.value
    }

    func delete(_ macId: String) {
        SecItemDelete(query(macId) as CFDictionary)
    }
}

/// Unlocks the connected Mac: with the saved password after Face ID or Touch ID, or by asking for it.
@MainActor @Observable
public final class MacUnlocker {
    private let model: DisplayModel
    private let passwords: MacPasswords
    fileprivate(set) var asks = false
    public private(set) var busy = false
    fileprivate(set) var failure: String?

    public init(model: DisplayModel) {
        self.model = model
        passwords = MacPasswords(store: model.store)
    }

    /// "Face ID" or "Touch ID"; nil when this device has none set up, or the app doesn't say why it
    /// uses it (iOS ends an app that asks anyway, such as one that only embeds these screens).
    static var biometry: String? {
        guard Bundle.main.object(forInfoDictionaryKey: "NSFaceIDUsageDescription") != nil else { return nil }
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else { return nil }
        return switch context.biometryType {
        case .faceID: "Face ID"
        case .touchID: "Touch ID"
        case .opticID: "Optic ID"
        default: nil
        }
    }

    public func start() {
        guard !busy, let mac = model.mac else { return }
        failure = nil
        guard Self.biometry != nil, passwords.contains(mac.id) else {
            asks = true
            return
        }
        busy = true
        Task {
            defer { busy = false }
            do {
                let password = try await passwords.read(mac.id, reason: L("Unlock \(mac.name)"))
                await unlock(mac, with: password, saved: true)
            } catch MacPasswords.Failure.cancelled {
            } catch {
                asks = true
            }
        }
    }

    fileprivate func submit(_ password: String, remember: Bool) {
        guard !busy, !password.isEmpty, let mac = model.mac else { return }
        busy = true
        failure = nil
        Task {
            defer { busy = false }
            // Saved only once the Mac took it, so a typing mistake is never kept.
            guard await unlock(mac, with: password, saved: false) else { return }
            if remember { try? passwords.save(password, for: mac.id) }
            asks = false
        }
    }

    @discardableResult private func unlock(_ mac: PairedMac, with password: String, saved: Bool) async -> Bool {
        do {
            // Another Mac may have been chosen while Face ID was on the screen.
            guard model.mac?.id == mac.id else { return false }
            try await model.unlock(password: password)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            return true
        } catch {
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            failure = DisplayModel.message(error)
            // It was probably changed on the Mac. Trying it again and again would lock the Mac for longer.
            if saved, (error as? DisplayError)?.code == .unlockFailed { passwords.delete(mac.id) }
            asks = true
            return false
        }
    }
}

public extension View {
    /// Shows the password question of `unlocker` when it needs one.
    func unlocking(_ unlocker: MacUnlocker, macName: String) -> some View {
        modifier(UnlockSheet(unlocker: unlocker, macName: macName))
    }
}

private struct UnlockSheet: ViewModifier {
    @Bindable var unlocker: MacUnlocker
    let macName: String

    func body(content: Content) -> some View {
        content.sheet(isPresented: $unlocker.asks) { PasswordForm(unlocker: unlocker, macName: macName) }
    }
}

private struct PasswordForm: View {
    let unlocker: MacUnlocker
    let macName: String
    @State private var password = ""
    @State private var remember = true
    @State private var biometry = MacUnlocker.biometry
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField(L("Mac password"), text: $password)
                        .focused($focused)
                        .submitLabel(.go)
                        .onSubmit(submit)
                    if let biometry {
                        Toggle(L("Use \(biometry) next time"), isOn: $remember)
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: 8) {
                        if let failure = unlocker.failure {
                            Label(failure, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                        }
                        Text(L("Remote Display on the Mac types it at the lock screen. It goes only to that Mac, encrypted, and is saved only on this device."))
                    }
                }
            }
            .navigationTitle(macName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if unlocker.busy {
                        ProgressView()
                    } else {
                        Button(L("Unlock"), action: submit).disabled(password.isEmpty)
                    }
                }
            }
        }
        .onAppear { focused = true }
        .onChange(of: unlocker.busy) { _, busy in
            guard !busy, unlocker.failure != nil else { return }
            password = ""
            focused = true
        }
        .interactiveDismissDisabled(unlocker.busy)
        .presentationDetents([.medium, .large])
    }

    private func submit() {
        unlocker.submit(password, remember: remember && biometry != nil)
    }
}
#endif
