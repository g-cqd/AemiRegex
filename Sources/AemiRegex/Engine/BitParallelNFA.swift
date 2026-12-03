/// Glushkov / Shift-Or bit-parallel NFA matcher for short byte patterns (`<= 64` byte positions)
/// (Baeza-Yates & Gonnet, CACM 1992; Navarro & Raffinot, *Flexible Pattern Matching in Strings*, 2002).
///
/// Packs the entire active automaton state set into a single `UInt64` register — zero heap traffic,
/// zero lazy-DFA state compilation, guaranteed $O(n)$ linear time at ~2 cycles/byte.
public struct BitParallelNFA: Sendable, Equatable {
    /// Per-byte bitmask `charMask[b]`: bit `p` is 1 iff position `p` accepts byte `b`.
    private let charMask: [UInt64]
    /// Per-position successor bitmask `follow[p]`: bits reachable after consuming position `p`.
    private let follow: [UInt64]
    /// Initial positions reachable before reading any byte (`first(R)`).
    private let firstMask: UInt64
    /// Accepting positions (`last(R)`).
    private let lastMask: UInt64
    /// Whether the empty string matches (`nullable(R)`).
    public let matchesEmpty: Bool
    /// Number of Glushkov positions (`1...64`).
    public let positionCount: Int
    /// Fast Shift-Or flag: true when `follow[p] == (1 << (p + 1))` for all `p` (pure concatenation of
    /// byte classes -> executes in 2 instructions per byte without per-bit follow expansion!).
    private let isPureShiftOr: Bool

    /// Compiles a pure concatenation of byte-set steps (each accepting any byte in `step`) into a
    /// Shift-Or bit-parallel NFA. Returns `nil` if `steps.isEmpty` or `steps.count > 64`.
    public init?(concatenation steps: [[UInt8]]) {
        guard !steps.isEmpty, steps.count <= 64 else { return nil }
        var masks = [UInt64](repeating: 0, count: 256)
        var follow = [UInt64](repeating: 0, count: steps.count)
        for (pos, allowed) in steps.enumerated() {
            let bit: UInt64 = 1 &<< UInt64(pos)
            for byte in allowed { masks[Int(byte)] |= bit }
            if pos + 1 < steps.count { follow[pos] = 1 &<< UInt64(pos + 1) }
        }
        self.charMask = masks
        self.follow = follow
        self.firstMask = 1
        self.lastMask = 1 &<< UInt64(steps.count - 1)
        self.matchesEmpty = false
        self.positionCount = steps.count
        self.isPureShiftOr = true
    }

    /// Compiles a general Glushkov NFA from explicit `(positionBytes, firstMask, lastMask, follow, matchesEmpty)`.
    public init?(
        positions: [[UInt8]],
        firstMask: UInt64,
        lastMask: UInt64,
        follow: [UInt64],
        matchesEmpty: Bool
    ) {
        guard !positions.isEmpty, positions.count <= 64, follow.count == positions.count else { return nil }
        var masks = [UInt64](repeating: 0, count: 256)
        for (pos, allowed) in positions.enumerated() {
            let bit: UInt64 = 1 &<< UInt64(pos)
            for byte in allowed { masks[Int(byte)] |= bit }
        }
        self.charMask = masks
        self.follow = follow
        self.firstMask = firstMask
        self.lastMask = lastMask
        self.matchesEmpty = matchesEmpty
        self.positionCount = positions.count
        self.isPureShiftOr = false
    }

    /// Returns `true` iff any substring of `bytes` matches (guaranteed $O(n)$ single pass).
    @inline(__always)
    public func containsMatch(in bytes: [UInt8]) -> Bool {
        if matchesEmpty { return true }
        return bytes.withUnsafeBufferPointer { buf in
            guard let base = buf.baseAddress else { return false }
            return unsafe containsMatch(base: base, count: buf.count)
        }
    }

    /// Pointer-level $O(n)$ unanchored search returning `true` on the first match end.
    @inline(__always)
    public func containsMatch(base: UnsafePointer<UInt8>, count: Int) -> Bool {
        if matchesEmpty { return true }
        guard count > 0 else { return false }
        return charMask.withUnsafeBufferPointer { maskBuf in
            guard let mBase = maskBuf.baseAddress else { return false }
            if isPureShiftOr {
                // Baeza-Yates–Gonnet Shift-Or (positive logic): 3 ALU ops per byte, zero branches inside step!
                var active: UInt64 = 0
                let accept = lastMask
                for i in 0 ..< count {
                    let b = Int(unsafe base[i])
                    let mask = unsafe mBase[b]
                    active = ((active &<< 1) | 1) & mask
                    if (active & accept) != 0 { return true }
                }
                return false
            }
            // General Glushkov bit-parallel step: expand `follow[p]` for each active bit.
            return follow.withUnsafeBufferPointer { fBuf in
                guard let fBase = fBuf.baseAddress else { return false }
                var nextReachable: UInt64 = firstMask
                let accept = lastMask
                for i in 0 ..< count {
                    let b = Int(unsafe base[i])
                    let mask = unsafe mBase[b]
                    let matched = (nextReachable | firstMask) & mask
                    if (matched & accept) != 0 { return true }
                    var succ: UInt64 = 0
                    var bits = matched
                    while bits != 0 {
                        let p = bits.trailingZeroBitCount
                        let f = unsafe fBase[p]
                        succ |= f
                        bits &= bits &- 1
                    }
                    nextReachable = succ
                }
                return false
            }
        }
    }

    /// Returns `true` iff the entire `bytes` sequence matches from start to end (anchored).
    public func wholeMatch(_ bytes: [UInt8]) -> Bool {
        if bytes.isEmpty { return matchesEmpty }
        var reachable = firstMask
        var matched: UInt64 = 0
        for byte in bytes {
            matched = reachable & charMask[Int(byte)]
            guard matched != 0 else { return false }
            var succ: UInt64 = 0
            var bits = matched
            while bits != 0 {
                let p = bits.trailingZeroBitCount
                succ |= follow[p]
                bits &= bits &- 1
            }
            reachable = succ
        }
        return (matched & lastMask) != 0
    }
}
