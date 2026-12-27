// EdgeAction, ModifierRequirement and HapticStrength adapted from SlideSense Settings.swift.
// See Resources/Licenses/SlideSense.txt.
import Foundation

public enum EdgeAction: String, CaseIterable, Sendable, Identifiable {
    case volume
    case brightness

    public var id: String { rawValue }
    public var label: String { rawValue.capitalized }

    public var symbolName: String {
        switch self {
        case .volume: "speaker.wave.2.fill"
        case .brightness: "sun.max.fill"
        }
    }
}

public enum ModifierRequirement: String, CaseIterable, Sendable, Identifiable {
    case none
    case fn
    case option
    case control
    case shift
    case command

    public var id: String { rawValue }
    public var label: String { self == .fn ? "Fn" : rawValue.capitalized }
    var keyTitle: String {
        switch self {
        case .none: "No key"
        case .fn: "Fn"
        case .option: "⌥ Option"
        case .control: "⌃ Control"
        case .shift: "⇧ Shift"
        case .command: "⌘ Command"
        }
    }

    func isSatisfied(by state: ModifierState) -> Bool {
        switch self {
        case .none: true
        case .fn: state.contains(.fn)
        case .option: state.contains(.option)
        case .control: state.contains(.control)
        case .shift: state.contains(.shift)
        case .command: state.contains(.command)
        }
    }
}

public enum HapticStrength: Sendable {
    case light
    case medium
    case strong
}
