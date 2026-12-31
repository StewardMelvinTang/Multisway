import Foundation

/// A window, as far as `AppWork` has to know it.
protocol AppWindow: Hashable, Sendable {
    var pid: pid_t { get }
}

/// Moves and resizes that have to wait for an app, on a queue of the app's own: one that takes its time holds up nobody but itself.
///
/// The app is asked where a window is. It answers as soon as it is free, and only then is decided what it does next: the newest that
/// is wanted of a window. What was wanted before that never reaches it. So an app that is still busy with one size gets the newest one next,
/// never a row of old ones. Its windows in front go first. While one of them wants one size after the other, one that lies behind has a
/// turn in between. A window that isn't there yet, because its app takes a moment for a new size, is looked at again until it is.
///
/// A window is either in here or in the hands of the window queue, never both: whoever asks or moves it from there takes it out first
/// (`stop`). So nothing in here may wait for the window queue.
final class AppWork<Window: AppWindow>: @unchecked Sendable {
    /// False once someone else has the window. To be asked before each move and resize.
    typealias IsWanted = @Sendable () -> Bool
    /// What is done with a window, from where it is. `wasSilent`: its app was too busy to say so for a while. Returns false when it isn't
    /// there yet: then the same is done again in a moment, unless something else is wanted of it by then.
    typealias Work = @Sendable (_ frame: CGRect, _ wasSilent: Bool, _ isWanted: IsWanted) -> Bool

    enum Answer {
        case frame(CGRect)
        /// The app is busy.
        case none
        /// There is no such window any more, or its app never says.
        case gone
    }

    private struct Job {
        let number: Int
        let window: Window
        let isBehind: Bool
        /// How often it may still be done again.
        var looks = 20
        let work: Work
    }

    /// How long a window that isn't there yet is left alone.
    private static var pause: Double { 0.05 }

    /// Only touched while `lock` is held, but for its queue.
    private final class App: @unchecked Sendable {
        let queue: DispatchQueue
        var waiting: [Job] = []
        var isAtWork = false
        /// The windows in front that had a turn since one behind had.
        var served: Set<Window> = []
        /// The windows that waited while the app gave no answer.
        var unanswered: Set<Window> = []
        /// The window whose turn it is, until that is over.
        var turn: (window: Window, end: DispatchGroup)?

        init(_ pid: pid_t) {
            queue = DispatchQueue(label: "com.multisway.app-\(pid)", qos: .userInitiated)
        }

        var next: Int? {
            waiting.firstIndex { !$0.isBehind && !served.contains($0.window) } ?? waiting.firstIndex(where: \.isBehind) ?? waiting.indices.first
        }
    }

    private let ask: @Sendable (Window) -> Answer
    private let lock = NSLock()
    private var apps: [pid_t: App] = [:]
    /// The newest that is wanted of each window, until it is done.
    private var newest: [Window: Int] = [:]
    private var count = 0

    /// - Parameter ask: asks the app where a window is, and waits a moment for the answer.
    init(ask: @escaping @Sendable (Window) -> Answer) {
        self.ask = ask
    }

    /// - Parameter behind: nobody sees this window now.
    func want(of window: Window, behind: Bool = false, _ work: @escaping Work) {
        lock.withLock {
            count += 1
            newest[window] = count
            let app = apps[window.pid] ?? App(window.pid)
            apps[window.pid] = app
            let job = Job(number: count, window: window, isBehind: behind, work: work)
            // In the place of the one before, so each window of an app gets its turn.
            if let index = app.waiting.firstIndex(where: { $0.window == window }) { app.waiting[index] = job } else { app.waiting.append(job) }
            guard !app.isAtWork else { return }
            app.isAtWork = true
            app.queue.async { self.workOff(app) }
        }
    }

    /// Whether the window is in here: not everything that is wanted of it is done.
    func has(_ window: Window) -> Bool {
        lock.withLock { newest[window] != nil }
    }

    /// Whether its app has something to do for the window right now. Whoever asks it anything would have to wait for that.
    func isAtWork(on window: Window) -> Bool {
        lock.withLock { apps[window.pid].map { $0.turn?.window == window || $0.waiting.contains { $0.window == window } } ?? false }
    }

    /// Takes a window out of here. Nothing from here reaches it after this. What its app has been asked by then it still does, before
    /// anything it is asked from now on.
    func stop(_ window: Window) {
        // One question or request may be on its way. The app answers nobody else before that anyway.
        drop(window)?.wait()
    }

    /// Nothing more is wanted of a window: it has gone, or the user has it in hand. Returns what is still under way.
    @discardableResult
    func drop(_ window: Window) -> DispatchGroup? {
        lock.withLock {
            newest[window] = nil
            guard let app = apps[window.pid] else { return nil }
            app.waiting.removeAll { $0.window == window }
            return app.turn.flatMap { $0.window == window ? $0.end : nil }
        }
    }

    /// The app has quit.
    func forget(_ pid: pid_t) {
        lock.withLock {
            apps.removeValue(forKey: pid)?.waiting.removeAll()
            newest = newest.filter { $0.key.pid != pid }
        }
    }

    private func workOff(_ app: App) {
        while let turn = beginTurn(app) {
            switch ask(turn.window) {
            case .frame(let frame):
                if let (job, wasSilent) = take(app, turn.window) {
                    let isThere = job.work(frame, wasSilent) { self.has(job.window) }
                    if isThere || job.looks == 0 { finish(job) } else { app.queue.asyncAfter(deadline: .now() + Self.pause) { self.again(job, app) } }
                }
            // It is asked again.
            case .none: lock.withLock { app.unanswered.formUnion(app.waiting.map(\.window)) }
            case .gone: drop(turn.window)
            }
            lock.withLock { app.turn = nil }
            turn.end.leave()
        }
    }

    private func finish(_ job: Job) {
        lock.withLock { if newest[job.window] == job.number { newest[job.window] = nil } }
    }

    /// On the app's queue, so nothing else is under way there.
    private func again(_ job: Job, _ app: App) {
        var job = job
        job.looks -= 1
        lock.withLock {
            guard newest[job.window] == job.number else { return }
            app.waiting.append(job)
            app.isAtWork = true
        }
        workOff(app)
    }

    /// Nil when there is nothing left to do.
    private func beginTurn(_ app: App) -> (window: Window, end: DispatchGroup)? {
        lock.withLock {
            guard let next = app.next else {
                app.isAtWork = false
                app.served.removeAll()
                app.unanswered.removeAll()
                return nil
            }
            let end = DispatchGroup()
            end.enter()
            app.turn = (app.waiting[next].window, end)
            return app.turn
        }
    }

    /// What is wanted of the window now that its app has answered. Nil when it isn't the next one any more.
    private func take(_ app: App, _ window: Window) -> (job: Job, wasSilent: Bool)? {
        lock.withLock {
            guard let next = app.next, app.waiting[next].window == window else { return nil }
            if app.waiting[next].isBehind { app.served.removeAll() } else { app.served.insert(window) }
            return (app.waiting.remove(at: next), app.unanswered.remove(window) != nil)
        }
    }
}
