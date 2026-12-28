import Foundation
import LocalAuthentication
import Security

/// Opens the lock with the face or the finger of the owner.
public protocol Biometrics: Sendable {
    /// What the device has. Nil when it has neither.
    var kind: BiometricKind? { get }
    /// Asks once, and remembers the faces or fingers that the device knows now.
    func turnOn(asking texts: BiometricTexts) async -> BiometricAnswer
    /// Asks with the prompt of the system.
    func ask(_ texts: BiometricTexts) async -> BiometricAnswer
    func turnOff()
}

public enum BiometricKind: Sendable {
    case face, finger

    /// Apple writes the name in the same way in every language, and never on two lines.
    public var name: String { self == .face ? "Face\u{A0}ID" : "Touch\u{A0}ID" }
}

/// What the prompt of the system says.
public struct BiometricTexts: Sendable {
    let reason: String
    let cancel: String

    /// `cancel` is the button that leads to the PIN. There is none for the passcode of the device.
    public init(reason: String, cancel: String) {
        self.reason = reason
        self.cancel = cancel
    }
}

public enum BiometricAnswer: Sendable, Equatable {
    case match
    /// The person has closed the prompt, or it did not know them.
    case noMatch
    /// The device knows other faces or fingers than when this was turned on.
    case changed
    /// The device knows none.
    case notEnrolled
    /// Too many tries. The device wants its passcode first.
    case paused
    /// The person does not let the app use it.
    case denied
    case failed
}

/// The Face ID or Touch ID of this device.
///
/// An item of the Keychain belongs to the faces or fingers that the device knew when it was made. The system does not
/// give it to a new one, so it tells the two apart. The prompt comes first, because it says why there was no match.
public struct DeviceBiometrics: Biometrics {
    private static let service = "inventario.lock.biometrics"
    private let service: String

    public init() { self.init(service: Self.service) }

    init(service: String) { self.service = service }

    public var kind: BiometricKind? {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        return switch context.biometryType {
        case .faceID: .face
        case .touchID: .finger
        default: nil
        }
    }

    @concurrent
    public func turnOn(asking texts: BiometricTexts) async -> BiometricAnswer {
        let context = LAContext()
        let answer = await prompt(context, texts)
        guard answer == .match else { return answer }
        turnOff()
        guard let rule = SecAccessControlCreateWithFlags(
            nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, .biometryCurrentSet, nil
        ) else { return .failed }
        let item = query.merging([kSecValueData: Data("open".utf8), kSecAttrAccessControl: rule]) { $1 }
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess ? .match : .failed
    }

    @concurrent
    public func ask(_ texts: BiometricTexts) async -> BiometricAnswer {
        // A new face would only see the prompt succeed and the app stay closed.
        if status(LAContext(), asks: false) == errSecItemNotFound { return .changed }
        let context = LAContext()
        let answer = await prompt(context, texts)
        guard answer == .match else { return answer }
        // The device has just known somebody. If the item is not for them, they are new.
        return switch status(context, asks: true) {
        case errSecSuccess: .match
        case errSecItemNotFound, errSecAuthFailed: .changed
        default: .failed
        }
    }

    public func turnOff() { SecItemDelete(query as CFDictionary) }

    private var query: [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: "open",
            kSecAttrSynchronizable: false, kSecUseDataProtectionKeychain: true
        ]
    }

    /// What the Keychain says when somebody wants the item. Without `asks` it shows no prompt.
    private func status(_ context: LAContext, asks: Bool) -> OSStatus {
        context.interactionNotAllowed = !asks
        var found: CFTypeRef?
        let query = query.merging([kSecReturnData: true, kSecUseAuthenticationContext: context]) { $1 }
        return SecItemCopyMatching(query as CFDictionary, &found)
    }

    private func prompt(_ context: LAContext, _ texts: BiometricTexts) async -> BiometricAnswer {
        // An empty title takes the button away that would ask for the passcode of the device.
        context.localizedFallbackTitle = ""
        context.localizedCancelTitle = texts.cancel
        do {
            let isKnown = try await context.evaluatePolicy(
                .deviceOwnerAuthenticationWithBiometrics, localizedReason: texts.reason
            )
            return isKnown ? .match : .noMatch
        } catch let error as LAError {
            return switch error.code {
            case .biometryNotEnrolled, .passcodeNotSet: .notEnrolled
            case .biometryLockout: .paused
            case .biometryNotAvailable: .denied
            default: .noMatch
            }
        } catch {
            return .failed
        }
    }
}
