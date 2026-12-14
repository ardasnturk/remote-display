import RemoteDisplayKit

/// The keys and mouse buttons this Mac has pressed on the other Mac and not let go of yet,
/// so they can be let go when focus leaves, the window closes or the stream ends.
public struct HeldInput: Sendable {
    private var keys: Set<UInt16> = []
    private var buttons: Set<PointerInput.Button> = []

    public init() {}

    public func isHeld(_ keyCode: UInt16) -> Bool { keys.contains(keyCode) }

    public mutating func key(_ keyCode: UInt16, down: Bool) {
        if down { keys.insert(keyCode) } else { keys.remove(keyCode) }
    }

    public mutating func button(_ button: PointerInput.Button, down: Bool) {
        if down { buttons.insert(button) } else { buttons.remove(button) }
    }

    /// Everything still held, sorted, and forgets it.
    public mutating func releaseAll() -> (keys: [UInt16], buttons: [PointerInput.Button]) {
        defer { keys = []; buttons = [] }
        return (keys.sorted(), buttons.sorted { $0.rawValue < $1.rawValue })
    }
}
