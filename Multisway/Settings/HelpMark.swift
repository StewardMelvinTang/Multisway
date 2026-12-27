import SwiftUI

/// A question mark beside a setting, for what its name can't say. A click opens the explanation, so a finger can too, and
/// the pointer resting on it shows the same text.
struct HelpMark: View {
    private let text: String
    private let subject: String
    @State private var isOpen = false

    /// `subject`: the setting it stands beside.
    init(_ text: String, about subject: String) {
        self.text = text
        self.subject = subject
    }

    var body: some View {
        Button { isOpen.toggle() } label: {
            Image(systemName: "questionmark.circle")
                .foregroundStyle(.secondary)
                .padding(5)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // What a setting does is worth knowing while it is dimmed too.
        .environment(\.isEnabled, true)
        // The target is larger than the mark, without making the row higher.
        .padding(-5)
        .help(text)
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 250, alignment: .leading)
                .padding(14)
        }
        .accessibilityLabel("About “\(subject)”")
        .accessibilityHint(text)
    }
}

/// A setting's name with a question mark behind it, as a row's label.
struct ExplainedLabel: View {
    let title: String
    let help: String

    init(_ title: String, help: String) {
        self.title = title
        self.help = help
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(title)
            HelpMark(help, about: title)
        }
    }
}

/// A switch with a question mark behind its name.
struct ExplainedToggle: View {
    let title: String
    let help: String
    @Binding var isOn: Bool

    init(_ title: String, isOn: Binding<Bool>, help: String) {
        self.title = title
        self.help = help
        _isOn = isOn
    }

    var body: some View {
        Toggle(isOn: $isOn) { ExplainedLabel(title, help: help) }
    }
}
