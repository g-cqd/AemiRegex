/// Memoized lazy DFA driver for ``SymbolicRegex`` (RE#, POPL 2025): caches `(stateID, byte) -> nextStateID`
/// transitions so repeated bytes execute in a single flat array lookup (**guaranteed $O(n)$ linear time**).
///
/// The cache holds at most `maxStates` states. Past that, the match goes on with uncached derivatives, so the answer
/// stays exact and only the per-byte cost grows.
public struct SymbolicRegexMatcher: Sendable {
    private var states: [SymbolicRegex]
    private var stateIndex: [SymbolicRegex: Int]
    private var nullable: [Bool]
    private var transitions: [[Int]]
    private let deadStateID: Int
    private var startStateID: Int
    private let maxStates: Int

    public init(_ regex: SymbolicRegex, maxStates: Int = 4096) {
        let normalized = regex.eliminatingLookaheads()
        self.maxStates = Swift.max(16, maxStates)
        self.states = [.emptySet]
        self.stateIndex = [.emptySet: 0]
        self.nullable = [false]
        self.transitions = [[Int](repeating: 0, count: 256)]
        self.deadStateID = 0
        self.startStateID = 0
        // The cache holds at least 16 states and only the dead one yet, so the start state always fits.
        self.startStateID = intern(normalized) ?? deadStateID
    }

    /// Returns `true` iff the entire `bytes` sequence matches the compiled symbolic regex (guaranteed $O(n)$).
    public mutating func wholeMatch(_ bytes: [UInt8]) -> Bool {
        matches(bytes)
    }

    /// Convenience `String` whole-match overload, over the string's UTF-8 without a copy.
    public mutating func wholeMatch(_ text: String) -> Bool {
        matches(text.utf8)
    }

    private mutating func matches(_ bytes: some Sequence<UInt8>) -> Bool {
        var state = startStateID
        var rest = bytes.makeIterator()
        while let byte = rest.next() {
            if state == deadStateID { return false }
            let next = transitions[state][Int(byte)]
            if next >= 0 {
                state = next
                continue
            }
            let derivative = states[state].derivative(by: byte)
            guard let target = intern(derivative) else {
                // The cache is full: the rest is matched with derivatives alone, which stay exact.
                var expression = derivative
                while let byte = rest.next() {
                    if expression == .emptySet { return false }
                    expression = expression.derivative(by: byte)
                }
                return expression.isNullable
            }
            transitions[state][Int(byte)] = target
            state = target
        }
        return nullable[state]
    }

    /// The state for `expr`, added if new; nil when the cache is full.
    private mutating func intern(_ expr: SymbolicRegex) -> Int? {
        if let existing = stateIndex[expr] { return existing }
        guard states.count < maxStates else { return nil }
        let id = states.count
        states.append(expr)
        stateIndex[expr] = id
        nullable.append(expr.isNullable)
        transitions.append([Int](repeating: -1, count: 256))
        return id
    }
}
