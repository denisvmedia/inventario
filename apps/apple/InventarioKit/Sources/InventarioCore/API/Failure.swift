import Foundation

/// What went wrong, as a person reads it. Both mobile apps have the same names, with the exceptions that
/// `failures.json` lists.
///
/// A failure carries nothing else: neither the address nor the answer of the server reach a text or a log.
public enum Failure: Error, CaseIterable, Sendable {
    case invalidAddress, network, localNetworkDenied, certificate, server, unexpected
    case credentials, wrongCode, expired, forbidden, rateLimited, missing, conflict, lastSignIn, invalidFields, tooLarge
    case storage, camera, label
    case passwordShort, passwordLong, passwordCommon, passwordPersonal, passwordPattern
    case wrongPassword, registrationClosed, soleOwner, ownsContent
    case tokenLimit, tokenInventory, feedbackClosed, photoRefused, photoMissing, photoUnreadable
    case ssoCanceled, ssoUnavailable, ssoExpired, ssoLinkRequired, ssoTaken, ssoSecondAccount
    case ssoPendingApproval
    case exportChanged, batchChanged, scanUnavailable, scanFailed
    case lastOwner, lastMember, ownerRole, inventoryDeleted, inventoriesChanged, invitedAddress, wrongSlug
    case operatorTwoStep, operatorRole, slugTaken, domainTaken, domainReserved, ownAddress, ownAccount
    case operatorAccount, userBlocked, tenantStopped, settingsChanged
    case currencyChanging, currencyPreview, currencyLimit, currencyFixed, restoreRunning
}

extension Failure {
    /// The key of the text that a person sees.
    public var textKey: String {
        switch self {
        case .invalidAddress: "error_address"
        case .network: "error_network"
        case .localNetworkDenied: "error_local_network"
        case .certificate: "error_certificate"
        case .server: "error_server"
        case .unexpected: "error_unexpected"
        case .credentials: "error_credentials"
        case .wrongCode: "error_wrong_code"
        case .passwordShort: "error_password_short"
        case .passwordLong: "error_password_long"
        case .passwordCommon: "error_password_common"
        case .passwordPersonal: "error_password_personal"
        case .passwordPattern: "error_password_pattern"
        case .wrongPassword: "error_wrong_password"
        case .registrationClosed: "error_registration_closed"
        case .soleOwner: "error_sole_owner"
        case .ownsContent: "error_owns_content"
        case .tokenLimit: "error_token_limit"
        case .tokenInventory: "error_token_inventory"
        case .feedbackClosed: "error_feedback_closed"
        case .photoRefused: "error_photo_refused"
        case .photoMissing: "error_photo_missing"
        case .photoUnreadable: "photo_unreadable"
        case .expired: "error_expired"
        case .forbidden: "error_forbidden"
        case .rateLimited: "error_rate"
        case .missing: "error_missing"
        case .conflict: "error_conflict"
        case .lastSignIn: "error_last_sign_in"
        case .invalidFields: "error_fields"
        case .tooLarge: "error_size"
        case .storage: "error_storage"
        case .camera: "error_camera"
        case .label: "error_label"
        case .ssoCanceled: "sso_canceled"
        case .ssoUnavailable: "sso_unavailable"
        case .ssoExpired: "sso_expired"
        case .ssoLinkRequired: "sso_link_required"
        case .ssoTaken: "sso_taken"
        case .ssoSecondAccount: "sso_second_account"
        case .ssoPendingApproval: "sso_pending_approval"
        case .exportChanged: "export_changed"
        case .batchChanged: "batch_changed"
        case .scanUnavailable: "scan_unavailable"
        case .scanFailed: "scan_failed"
        case .lastOwner: "error_last_owner"
        case .lastMember: "error_last_member"
        case .ownerRole: "error_owner_role"
        case .inventoryDeleted: "error_inventory_deleted"
        case .inventoriesChanged: "error_inventories_changed"
        case .invitedAddress: "error_invited_address"
        case .wrongSlug: "error_wrong_slug"
        case .operatorTwoStep: "error_operator_two_step"
        case .operatorRole: "error_operator_role"
        case .slugTaken: "error_slug_taken"
        case .domainTaken: "error_domain_taken"
        case .domainReserved: "error_domain_reserved"
        case .ownAddress: "error_own_address"
        case .ownAccount: "error_own_account"
        case .operatorAccount: "error_operator_account"
        case .userBlocked: "error_user_blocked"
        case .tenantStopped: "error_tenant_stopped"
        case .settingsChanged: "error_settings_changed"
        case .currencyChanging: "currency_changing"
        case .currencyPreview: "error_currency_preview"
        case .currencyLimit: "error_currency_limit"
        case .currencyFixed: "error_currency_fixed"
        case .restoreRunning: "error_restore_running"
        }
    }
}

// MARK: - Answers

extension Failure {
    /// What an answer with this HTTP status means. The code in its body says more than the status.
    public init(status: Int, answer: Data) {
        // The second-step forms return plain text on refusal. On a 401 the same words mean a failed sign-in.
        if status == 422, let message = String(data: answer, encoding: .utf8) {
            switch message.trimmed {
            case "Invalid credentials": self = .wrongPassword
            case "Invalid code": self = .wrongCode
            default: self = Self.reason(in: answer) ?? .invalidFields
            }
        } else {
            self = Self.reason(in: answer) ?? Self.meaning(of: status)
        }
    }

    private static func reason(in answer: Data) -> Failure? {
        guard let answer = try? JSONValue(json: answer) else { return nil }
        return reasons[(answer["errors"].list.first ?? answer)["code"].text] ?? providerReasons[answer["error"].text]
    }

    private static let reasons: [String: Failure] = [
        "group.last_owner": .lastOwner,
        "group.last_member": .lastMember,
        "group.owner_required": .ownerRole,
        "group.not_active": .inventoryDeleted,
        "invite.email_mismatch": .invitedAddress,
        "validation_password_too_short": .passwordShort,
        "validation_password_too_long": .passwordLong,
        "validation_password_common": .passwordCommon,
        "validation_password_personal": .passwordPersonal,
        "validation_password_pattern": .passwordPattern,
        "api_token.invalid_password": .wrongPassword,
        "api_token.invalid_mfa_code": .wrongCode,
        "api_token.limit_reached": .tokenLimit,
        "api_token.group_not_allowed": .tokenInventory,
        "auth.delete.invalid_password": .wrongPassword,
        "auth.delete.last_owner": .soleOwner,
        "auth.delete.owns_content": .ownsContent,
        "auth.delete.groups_changed": .inventoriesChanged,
        "feedback.not_configured": .feedbackClosed,
        "commodity_scan.provider_disabled": .scanUnavailable,
        "intake.queue_full": .rateLimited,
        "backoffice.mfa_not_implemented": .operatorTwoStep,
        "admin.role_required": .operatorRole,
        "tenant.slug_taken": .slugTaken,
        "tenant.domain_taken": .domainTaken,
        "tenant.domain_reserved": .domainReserved,
        "admin.tenant.serves_this_host": .ownAddress,
        "admin.block.self_blocked": .ownAccount,
        "admin.block.admin_requires_force": .operatorAccount,
        "admin.impersonate.target_is_admin": .operatorAccount,
        "admin.impersonate.target_blocked": .userBlocked,
        "tenant.not_active": .tenantStopped,
        "currency_migration.migration_in_progress": .currencyChanging,
        "currency_migration.locked": .currencyChanging,
        "currency_migration.preview_expired": .currencyPreview,
        "currency_migration.state_changed": .currencyPreview,
        "currency_migration.daily_cap_reached": .currencyLimit,
        "currency_migration.feature_disabled": .currencyFixed,
        "currency_migration.restore_in_progress": .restoreRunning,
        "admin.tenant.ai_vision_conflict": .settingsChanged
    ]

    /// The sign-in with a provider has its reasons in another field.
    private static let providerReasons: [String: Failure] = [
        "second_account": .ssoSecondAccount,
        "link_required": .ssoLinkRequired,
        "pending_approval": .ssoPendingApproval
    ]

    private static func meaning(of status: Int) -> Failure {
        switch status {
        case 400, 422: .invalidFields
        case 401: .credentials
        case 403: .forbidden
        case 404: .missing
        case 409: .conflict
        case 413: .tooLarge
        case 429: .rateLimited
        case 500...599: .server
        default: .unexpected
        }
    }
}

// MARK: - Requests without an answer

extension Failure {
    /// Why a request got no answer.
    init(_ error: URLError) {
        self = switch error.code {
        case .secureConnectionFailed, .serverCertificateHasBadDate, .serverCertificateUntrusted,
            .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid, .clientCertificateRejected,
            .clientCertificateRequired, .appTransportSecurityRequiresSecureConnection:
            .certificate
        case .badServerResponse, .cannotParseResponse, .cannotDecodeRawData, .cannotDecodeContentData:
            .unexpected
        case .fileDoesNotExist, .cannotOpenFile, .noPermissionsToReadFile:
            .storage
        default:
            Self.isLocalNetworkDenied(error as NSError) ? .localNetworkDenied : .network
        }
    }

    /// The system reports a refused permission for the local network as "not connected to the internet". Only the
    /// description of the network path tells the two apart, and it is in the error itself or in an underlying one.
    private static func isLocalNetworkDenied(_ error: NSError) -> Bool {
        if let path = error.userInfo["_NSURLErrorNWPathKey"],
            String(describing: path).localizedCaseInsensitiveContains("local network prohibited") {
            return true
        }
        return error.underlyingErrors.contains { isLocalNetworkDenied($0 as NSError) }
    }
}
