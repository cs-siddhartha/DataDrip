import Foundation
import CDatabase

enum CancellationTarget {
    case sqlite(OpaquePointer)
    case postgres(UnsafeMutableRawPointer)

    func cancel() {
        switch self {
        case .sqlite(let handle): sqlite3_interrupt(handle)
        case .postgres(let handle): _ = dd_cancel(handle)
        }
    }

    func dispose() {
        if case .postgres(let handle) = self { dd_free_cancel(handle) }
    }
}

/// An actor blocked inside a native driver cannot process its own cancellation message.
/// The lock protects the native cancellation handle until a concurrent cancellation has returned.
public final class QueryCancellation: @unchecked Sendable {
    private enum State { case pending, claimed, installed(CancellationTarget), finished }
    private let lock = NSLock()
    private var state = State.pending
    private var requested = false
    private var installationWaiters: [CheckedContinuation<Bool, Never>] = []

    public init() {}

    /// PostgreSQL cancellation can perform blocking network I/O, so callers always await it off their actor.
    public func cancel() async { cancelInstalledQuery() }

    /// Returns true while a native target is installed, or false if execution ends before installation.
    public func waitUntilInstalled() async -> Bool {
        await withCheckedContinuation { continuation in
            lock.lock()
            switch state {
            case .installed:
                lock.unlock()
                continuation.resume(returning: true)
            case .finished:
                lock.unlock()
                continuation.resume(returning: false)
            case .pending, .claimed:
                if requested {
                    lock.unlock()
                    continuation.resume(returning: false)
                } else {
                    installationWaiters.append(continuation)
                    lock.unlock()
                }
            }
        }
    }

    /// Claim before connecting or sending SQL; a rejected reuse must never finish another operation's lifetime.
    func withExecution<Result>(_ operation: () throws -> Result) throws -> Result {
        try claim()
        defer { finish() }
        try checkRequest()
        return try operation()
    }

    private func claim() throws {
        lock.lock(); defer { lock.unlock() }
        guard case .pending = state else {
            throw DatabaseError("The query cancellation token has already been used.")
        }
        state = .claimed
    }

    func install(_ target: CancellationTarget) throws {
        lock.lock()
        guard case .claimed = state else {
            lock.unlock()
            target.dispose()
            throw DatabaseError("The query cancellation token has already been used.")
        }
        state = .installed(target)
        if requested { target.cancel() }
        let waiters = installationWaiters
        installationWaiters = []
        lock.unlock()
        for waiter in waiters { waiter.resume(returning: true) }
    }

    var isRequested: Bool {
        lock.lock(); defer { lock.unlock() }
        return requested
    }

    func checkRequest() throws {
        if isRequested { throw DatabaseError("Cancelled") }
    }

    private func finish() {
        lock.lock()
        if case .installed(let target) = state { target.dispose() }
        state = .finished
        let waiters = installationWaiters
        installationWaiters = []
        lock.unlock()
        for waiter in waiters { waiter.resume(returning: false) }
    }

    private func cancelInstalledQuery() {
        lock.lock()
        guard !requested else { lock.unlock(); return }
        requested = true
        if case .installed(let target) = state { target.cancel() }
        let waiters = installationWaiters
        installationWaiters = []
        lock.unlock()
        for waiter in waiters { waiter.resume(returning: false) }
    }
}
