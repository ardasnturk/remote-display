import Foundation
import Synchronization

public struct TimeoutError: Error, Sendable {}

/// Resumes a continuation exactly once, whichever side gets there first.
final class ResumeOnce<T: Sendable>: Sendable {
    private let state = Mutex<(CheckedContinuation<T, Error>?, Result<T, Error>?)>((nil, nil))

    func install(_ continuation: CheckedContinuation<T, Error>) {
        let early = state.withLock { state -> Result<T, Error>? in
            if let result = state.1 { return result }
            state.0 = continuation
            return nil
        }
        if let early { continuation.resume(with: early) }
    }

    @discardableResult
    func resume(with result: Result<T, Error>) -> Bool {
        let action = state.withLock { state -> (CheckedContinuation<T, Error>?, Bool) in
            if state.1 != nil { return (nil, false) }
            state.1 = result
            let continuation = state.0
            state.0 = nil
            return (continuation, true)
        }
        action.0?.resume(with: result)
        return action.1
    }
}

/// Runs `operation`; throws `TimeoutError` if it takes longer than `seconds`.
public func withTimeout<T: Sendable>(
    seconds: Double,
    operation: @escaping @Sendable () async throws -> T
) async throws -> T {
    let once = ResumeOnce<T>()
    let worker = Mutex<Task<Void, Never>?>(nil)
    return try await withTaskCancellationHandler {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<T, Error>) in
            once.install(continuation)
            let task = Task {
                do {
                    once.resume(with: .success(try await operation()))
                } catch {
                    once.resume(with: .failure(error))
                }
            }
            worker.withLock { $0 = task }
            Task {
                try? await Task.sleep(for: .seconds(seconds))
                if once.resume(with: .failure(TimeoutError())) { task.cancel() }
            }
        }
    } onCancel: {
        if once.resume(with: .failure(CancellationError())) {
            worker.withLock { $0?.cancel() }
        }
    }
}

/// JSON with the settings both apps share: ISO 8601 dates, sorted keys.
public enum DisplayJSON {
    public static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(value)
    }

    public static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(type, from: data)
    }
}
