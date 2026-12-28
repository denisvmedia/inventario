import Foundation
import InventarioCore

extension ProviderSettings {
    var notice: LocalizedStringResource {
        switch source {
        case "group": .Recognition.aiSourceGroup
        case "group_off", "off": .Recognition.aiSourceOff
        case "none": .Recognition.aiSourceNone
        case "tenant": .Recognition.aiSourceTenant
        default: .Recognition.aiSourceServer
        }
    }
}

extension PhotoProvider {
    var name: String {
        switch kind {
        case "anthropic": "Anthropic (Claude)"
        case "openai": "OpenAI"
        default: kind
        }
    }
}

extension RecognitionMode {
    var title: LocalizedStringResource {
        switch self {
        case .inherit: .Recognition.aiInherit
        case .custom: .Recognition.aiCustom
        case .off: .Recognition.aiOff
        }
    }

    var hint: LocalizedStringResource {
        switch self {
        case .inherit: .Recognition.aiInheritHint
        case .custom: .Recognition.aiCustomHint
        case .off: .Recognition.aiOffHint
        }
    }
}

extension RecognitionEffort {
    var title: LocalizedStringResource {
        switch self {
        case .usual: .Recognition.effortDefault
        case .minimal: .Recognition.effortMinimal
        case .low: .Recognition.effortLow
        case .medium: .Recognition.effortMedium
        case .high: .Recognition.effortHigh
        case .xhigh: .Recognition.effortXhigh
        case .max: .Recognition.effortMax
        }
    }
}
