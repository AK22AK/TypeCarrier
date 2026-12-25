import Foundation

/// The 外观 setting, the same three choices on every platform. Stored by raw value.
public enum AppAppearance: String, CaseIterable, Sendable {
    case system, light, dark

    /// An unset or unknown stored value follows the system.
    public init(storedValue: String?) {
        self = storedValue.flatMap(Self.init(rawValue:)) ?? .system
    }

    public var title: String {
        switch self {
        case .system: "跟随系统"
        case .light: "浅色"
        case .dark: "深色"
        }
    }
}
