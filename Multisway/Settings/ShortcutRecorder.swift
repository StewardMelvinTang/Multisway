import AppKit
import SwiftUI

/// Click, then press a key combination. Escape cancels; Delete clears.
/// While listening it shows the modifiers being held, and global hotkeys are released
/// (via `onRecordingChange`) so pressing an existing combination reaches the recorder.
struct ShortcutRecorder: View {
    let combo: KeyCombo?
    var placeholder = "Record Shortcut"
    /// Returns an error message to show when the combination can't be used.
    let onRecord: (KeyCombo) -> String?
    var onClear: (() -> Void)?
    var onRecordingChange: (Bool) -> Void = { _ in }
    @State private var message: String?
    @State private var recording = false
    @State private var cancelTick = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                RecorderField(combo: combo, placeholder: placeholder, cancelTick: cancelTick, onRecord: { combo in
                    message = onRecord(combo)
                }, onClear: onClear.map { clear in { message = nil; clear() } }, onInvalid: {
                    message = "Include ⌃ or ⌘. macOS doesn’t allow ⌥ or ⌥⇧ alone for global shortcuts. Function keys work alone."
                }, onRecordingChange: { isRecording in
                    if isRecording { message = nil }
                    recording = isRecording
                    onRecordingChange(isRecording)
                })
                .frame(width: 118, height: 22)
                // While listening, × stops listening and keeps the current shortcut.
                // Otherwise it removes the shortcut.
                if recording || (combo != nil && onClear != nil) {
                    Button {
                        message = nil
                        if recording { cancelTick += 1 } else { onClear?() }
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(recording ? "Stop Listening" : "Remove Shortcut")
                    .accessibilityLabel(recording ? "Stop Listening" : "Remove Shortcut")
                }
            }
            // Lines the row's name up with the text in the field. By itself an AppKit view stands on its upper edge, and
            // the name ends up above it.
            .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
            if let message {
                Text(message).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct RecorderField: NSViewRepresentable {
    let combo: KeyCombo?
    let placeholder: String
    let cancelTick: Int
    let onRecord: (KeyCombo) -> Void
    let onClear: (() -> Void)?
    let onInvalid: () -> Void
    let onRecordingChange: (Bool) -> Void

    func makeNSView(context: Context) -> RecorderView {
        let view = RecorderView()
        view.cancelTick = cancelTick
        return view
    }

    func updateNSView(_ view: RecorderView, context: Context) {
        if view.cancelTick != cancelTick {
            view.cancelTick = cancelTick
            // Outside this view update: stopping reports back into SwiftUI state.
            DispatchQueue.main.async { [weak view] in view?.cancelRecording() }
        }
        view.combo = combo
        view.placeholder = placeholder
        view.onRecord = onRecord
        view.onClear = onClear
        view.onInvalid = onInvalid
        view.onRecordingChange = onRecordingChange
        view.needsDisplay = true
    }
}

final class RecorderView: NSView {
    var combo: KeyCombo?
    var placeholder = ""
    var onRecord: ((KeyCombo) -> Void)?
    var onClear: (() -> Void)?
    var onInvalid: (() -> Void)?
    var onRecordingChange: ((Bool) -> Void)?
    var cancelTick = 0
    private var liveModifiers: NSEvent.ModifierFlags = []
    private(set) var isRecording = false {
        didSet {
            guard isRecording != oldValue else { return }
            liveModifiers = []
            needsDisplay = true
            onRecordingChange?(isRecording)
            setAccessibilityValue(isRecording ? "Listening" : (combo?.displayString ?? placeholder))
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel("Keyboard Shortcut")
    }

    required init?(coder: NSCoder) { nil }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        if isRecording {
            stop()
        } else {
            window?.makeFirstResponder(self)
            isRecording = true
        }
    }

    override func accessibilityPerformPress() -> Bool {
        window?.makeFirstResponder(self)
        isRecording = true
        return true
    }

    override func resignFirstResponder() -> Bool {
        isRecording = false
        return super.resignFirstResponder()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { isRecording = false }
        super.viewWillMove(toWindow: newWindow)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // ⌘-combinations arrive as key equivalents; capture them while listening.
        guard isRecording, event.type == .keyDown else { return super.performKeyEquivalent(with: event) }
        keyDown(with: event)
        return true
    }

    override func flagsChanged(with event: NSEvent) {
        guard isRecording else { return super.flagsChanged(with: event) }
        liveModifiers = event.modifierFlags.intersection([.control, .option, .shift, .command])
        needsDisplay = true
    }

    override func keyDown(with event: NSEvent) {
        guard isRecording else { return super.keyDown(with: event) }
        let flags = event.modifierFlags.intersection([.control, .option, .shift, .command])
        if event.keyCode == 53, flags.isEmpty { stop(); return }                   // Escape
        if (event.keyCode == 51 || event.keyCode == 117), flags.isEmpty {         // Delete
            stop()
            onClear?()
            return
        }
        guard let recorded = KeyCombo(event: event) else {
            NSSound.beep()
            onInvalid?()
            return
        }
        stop()
        onRecord?(recorded)
    }

    /// Stops listening without changing the shortcut.
    func cancelRecording() {
        if isRecording { stop() }
    }

    private func stop() {
        isRecording = false
        if window?.firstResponder === self { window?.makeFirstResponder(nil) }
    }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 6, yRadius: 6)
        (isRecording ? NSColor.controlAccentColor.withAlphaComponent(0.12) : NSColor.controlBackgroundColor).setFill()
        shape.fill()
        (isRecording ? NSColor.controlAccentColor : NSColor.separatorColor).setStroke()
        shape.lineWidth = isRecording ? 1.5 : 1
        shape.stroke()

        let text: String
        let color: NSColor
        if isRecording {
            var symbols = ""
            if liveModifiers.contains(.control) { symbols += "⌃" }
            if liveModifiers.contains(.option) { symbols += "⌥" }
            if liveModifiers.contains(.shift) { symbols += "⇧" }
            if liveModifiers.contains(.command) { symbols += "⌘" }
            text = symbols.isEmpty ? "Type shortcut…" : symbols + "…"
            color = .controlAccentColor
        } else if let combo {
            text = combo.displayString
            color = .labelColor
        } else {
            text = placeholder
            color = .secondaryLabelColor
        }
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: combo == nil || isRecording ? .regular : .medium),
            .foregroundColor: color,
        ]
        let size = (text as NSString).size(withAttributes: attributes)
        let origin = NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2)
        (text as NSString).draw(at: origin, withAttributes: attributes)
    }
}
