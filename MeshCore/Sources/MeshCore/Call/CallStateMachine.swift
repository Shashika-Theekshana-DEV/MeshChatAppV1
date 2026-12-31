import Foundation

public enum CallState: Equatable { case idle, ringing, connecting, inCall, ended }

public enum CallEvent { case dial, incoming, accept, mediaStarted, end, reset }

public struct CallStateMachine {
    public private(set) var state: CallState = .idle
    public init() {}

    /// Returns false (and changes nothing) for an illegal transition.
    @discardableResult
    public mutating func handle(_ event: CallEvent) -> Bool {
        let next: CallState
        switch (state, event) {
        case (.idle, .dial), (.idle, .incoming): next = .ringing
        case (.ringing, .accept): next = .connecting
        case (.connecting, .mediaStarted): next = .inCall
        case (.ringing, .end), (.connecting, .end), (.inCall, .end): next = .ended
        case (.ended, .reset): next = .idle
        default: return false
        }
        state = next
        return true
    }
}
