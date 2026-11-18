import CoreAudio
import Darwin
import os

/// Which processes are sending sound out, from Core Audio's process objects (macOS 14.2 and later):
/// `kAudioHardwarePropertyProcessObjectList`, and on each process object its PID, bundle identifier and
/// `kAudioProcessPropertyIsRunningOutput`. Event-driven: listeners on the list and on each process's
/// running flags; each change is read at once (notifications that arrive together, once). Nothing runs while nothing
/// changes. Reading these needs no microphone or audio capture permission. `AudioOwners` maps helper
/// processes to their apps.
@available(macOS 14.2, *)
final class AudioActivity: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.multisway.audio", qos: .utility)
    private let log = Logger(subsystem: "com.multisway.app", category: "Audio")
    private var running = false
    private var listBlock: AudioObjectPropertyListenerBlock?
    private var processBlocks: [AudioObjectID: AudioObjectPropertyListenerBlock] = [:]
    /// Watched on each process object. Core Audio announces a process starting or stopping its audio with
    /// `IsRunning`; `IsRunningOutput`, read then, says whether that includes output.
    private static let processSelectors = [kAudioProcessPropertyIsRunning, kAudioProcessPropertyIsRunningOutput]
    private var readScheduled = false
    private var last: [AudioOwners.Process]?
    private var onChange: (@MainActor @Sendable ([AudioOwners.Process]) -> Void)?

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    /// Starts listening; `onChange` gets every process with audio objects whenever one starts or stops
    /// playing (and once at the start).
    func start(onChange: @escaping @MainActor @Sendable ([AudioOwners.Process]) -> Void) {
        queue.async {
            self.onChange = onChange
            guard !self.running else { return }
            self.running = true
            var address = Self.address(kAudioHardwarePropertyProcessObjectList)
            let block = self.listener()
            let status = AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, self.queue, block)
            if status == noErr { self.listBlock = block } else {
                self.log.error("Audio: can’t watch the process list (\(status, privacy: .public))")
            }
            self.read()
        }
    }

    func stop() {
        queue.async {
            guard self.running else { return }
            self.running = false
            if let block = self.listBlock {
                var address = Self.address(kAudioHardwarePropertyProcessObjectList)
                _ = AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, self.queue, block)
            }
            self.listBlock = nil
            for (object, block) in self.processBlocks { self.unwatch(object, block) }
            self.processBlocks.removeAll()
            self.last = nil
            self.onChange = nil
        }
    }

    private func unwatch(_ object: AudioObjectID, _ block: @escaping AudioObjectPropertyListenerBlock) {
        for selector in Self.processSelectors {
            var address = Self.address(selector)
            _ = AudioObjectRemovePropertyListenerBlock(object, &address, queue, block)
        }
    }

    private func listener() -> AudioObjectPropertyListenerBlock {
        { [weak self] _, _ in self?.scheduleRead() }
    }

    /// Reads at once. Notifications that arrive together (several processes, or both flags of one) are
    /// read once: they are already queued when the read runs.
    private func scheduleRead() {
        guard running, !readScheduled else { return }
        readScheduled = true
        queue.async {
            self.readScheduled = false
            self.read()
        }
    }

    private func read() {
        guard running else { return }
        let objects = processObjects()
        // Watch each process's output flag; stop watching processes that are gone.
        for (object, block) in processBlocks where !objects.contains(object) {
            unwatch(object, block)
            processBlocks[object] = nil
        }
        for object in objects where processBlocks[object] == nil {
            let block = listener()
            var added = false
            for selector in Self.processSelectors {
                var address = Self.address(selector)
                if AudioObjectAddPropertyListenerBlock(object, &address, queue, block) == noErr { added = true }
            }
            if added { processBlocks[object] = block }
        }
        let processes = objects.compactMap { object -> AudioOwners.Process? in
            guard let pid: pid_t = value(object, kAudioProcessPropertyPID, initial: 0) else { return nil }
            let playing: UInt32 = value(object, kAudioProcessPropertyIsRunningOutput, initial: 0) ?? 0
            return AudioOwners.Process(pid: pid, bundleID: bundleID(object), isPlaying: playing != 0)
        }
        guard processes != last, let onChange else { return }
        last = processes
        DispatchQueue.main.async { onChange(processes) }
    }

    private func processObjects() -> [AudioObjectID] {
        var address = Self.address(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr,
              size > 0 else { return [] }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &objects) == noErr
        else { return [] }
        return Array(objects.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    private func value<T: BitwiseCopyable>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, initial: T) -> T? {
        var address = Self.address(selector)
        var value = initial
        var size = UInt32(MemoryLayout<T>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    private func bundleID(_ object: AudioObjectID) -> String? {
        var address = Self.address(kAudioProcessPropertyBundleID)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &name) == noErr, let name else { return nil }
        return name.takeRetainedValue() as String
    }
}

/// Parent processes, for finding the app a helper process belongs to.
enum ProcessTree {
    /// The parent process of `pid`, or nil.
    static func parent(of pid: pid_t) -> pid_t? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        let parent = info.kp_eproc.e_ppid
        return parent > 0 ? parent : nil
    }
}
