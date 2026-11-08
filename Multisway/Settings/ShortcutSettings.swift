import SwiftUI

@MainActor
@Observable
final class ShortcutSettings {
    private(set) var digits: [ShortcutAction: Int]
    var unavailable: [ShortcutAction] = []
    var onChange: (() -> Void)?

    init() {
        digits = Dictionary(uniqueKeysWithValues: ShortcutAction.allCases.map { action in
            let saved = UserDefaults.standard.object(forKey: Self.key(for: action)) as? Int
            let digit = saved.flatMap { (0...9).contains($0) ? $0 : nil } ?? action.rawValue
            return (action, digit)
        })
    }

    func setDigit(_ digit: Int, for action: ShortcutAction) {
        digits[action] = digit
        UserDefaults.standard.set(digit, forKey: Self.key(for: action))
        onChange?()
    }

    private static func key(for action: ShortcutAction) -> String {
        "shortcut.\(action)"
    }
}
