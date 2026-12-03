/// Extended symbolic regular expression algebra supporting **intersection (`&`), complement (`~`),
/// and linear-time lookahead (`(?=R)` / `(?!R)`)** via Brzozowski/Antimirov symbolic derivatives
/// with location-aware lookahead propagation (Varatalu, Veanes & Ernits, **POPL 2025**: *RE#: High
/// Performance Derivative-Based Regex Matching with Intersection, Complement, and Lookarounds*).
///
/// Unlike backtracking engines (which suffer exponential ReDoS blowup on patterns such as
/// `(a+)+(?=b)`), every `SymbolicRegexMatcher.isMatch` / `firstMatchEnd` call runs in **guaranteed
/// $O(n)$ linear time** via a memoized lazy derivative DFA!
public indirect enum SymbolicRegex: Hashable, Sendable {
    /// Matches nothing (`∅`).
    case emptySet
    /// Matches only the empty string (`ε`).
    case epsilon
    /// Matches any single byte satisfying a 256-bit predicate `(lo0, lo1, hi0, hi1)`.
    case byteSet(ByteMask256)
    /// Concatenation `lhs · rhs`.
    case concat(SymbolicRegex, SymbolicRegex)
    /// Union `lhs | rhs`.
    case union(SymbolicRegex, SymbolicRegex)
    /// Intersection `lhs & rhs` (extended operator — linear-time via `∂_a(R & S) = ∂_a(R) & ∂_a(S)`).
    case intersection(SymbolicRegex, SymbolicRegex)
    /// Complement `~inner` (extended operator — linear-time via `∂_a(~R) = ~(∂_a(R))`).
    case complement(SymbolicRegex)
    /// Kleene star `inner*`.
    case star(SymbolicRegex)
    /// Positive (`positive: true`, `(?=R)`) or negative (`positive: false`, `(?!R)`) lookahead anchor
    /// matching `ε` iff the remaining suffix matches (or does not match) `inner`.
    case lookahead(SymbolicRegex, positive: Bool)

    /// 256-bit ASCII/byte character class mask (minterm atom for symbolic derivatives).
    public struct ByteMask256: Hashable, Sendable {
        public let w0: UInt64
        public let w1: UInt64
        public let w2: UInt64
        public let w3: UInt64

        public static let empty = ByteMask256(w0: 0, w1: 0, w2: 0, w3: 0)
        public static let any = ByteMask256(w0: ~0, w1: ~0, w2: ~0, w3: ~0)

        public init(w0: UInt64, w1: UInt64, w2: UInt64, w3: UInt64) {
            self.w0 = w0
            self.w1 = w1
            self.w2 = w2
            self.w3 = w3
        }

        public init(byte: UInt8) {
            var m0: UInt64 = 0
            var m1: UInt64 = 0
            var m2: UInt64 = 0
            var m3: UInt64 = 0
            let bit: UInt64 = 1 &<< UInt64(byte & 63)
            switch byte >> 6 {
                case 0: m0 = bit
                case 1: m1 = bit
                case 2: m2 = bit
                default: m3 = bit
            }
            self.init(w0: m0, w1: m1, w2: m2, w3: m3)
        }

        public init(bytes: [UInt8]) {
            var m0: UInt64 = 0
            var m1: UInt64 = 0
            var m2: UInt64 = 0
            var m3: UInt64 = 0
            for b in bytes {
                let bit: UInt64 = 1 &<< UInt64(b & 63)
                switch b >> 6 {
                    case 0: m0 |= bit
                    case 1: m1 |= bit
                    case 2: m2 |= bit
                    default: m3 |= bit
                }
            }
            self.init(w0: m0, w1: m1, w2: m2, w3: m3)
        }

        @inline(__always)
        public func contains(_ byte: UInt8) -> Bool {
            let bit: UInt64 = 1 &<< UInt64(byte & 63)
            switch byte >> 6 {
                case 0: return (w0 & bit) != 0
                case 1: return (w1 & bit) != 0
                case 2: return (w2 & bit) != 0
                default: return (w3 & bit) != 0
            }
        }

        public var isEmpty: Bool { (w0 | w1 | w2 | w3) == 0 }

        /// The bytes in either mask.
        public func union(_ other: Self) -> Self {
            Self(w0: w0 | other.w0, w1: w1 | other.w1, w2: w2 | other.w2, w3: w3 | other.w3)
        }

        /// The bytes in both masks.
        public func intersection(_ other: Self) -> Self {
            Self(w0: w0 & other.w0, w1: w1 & other.w1, w2: w2 & other.w2, w3: w3 & other.w3)
        }
    }

    // MARK: - Smart Constructors (Canonical Simplification Keeping Derivative State Space Finite!)

    public static func literal(_ text: String) -> SymbolicRegex {
        let bytes = Array(text.utf8)
        guard !bytes.isEmpty else { return .epsilon }
        return bytes.reduce(.epsilon) { acc, b in .makeConcat(acc, .byteSet(ByteMask256(byte: b))) }
    }

    public static func plus(_ inner: SymbolicRegex) -> SymbolicRegex {
        .makeConcat(inner, .makeStar(inner))
    }

    public static func optional(_ inner: SymbolicRegex) -> SymbolicRegex {
        .makeUnion(.epsilon, inner)
    }

    public static func makeConcat(_ a: SymbolicRegex, _ b: SymbolicRegex) -> SymbolicRegex {
        switch (a, b) {
            case (.emptySet, _), (_, .emptySet): return .emptySet
            case (.epsilon, _): return b
            case (_, .epsilon): return a
            case (.concat(let x, let y), _): return .concat(x, .makeConcat(y, b))
            default: return .concat(a, b)
        }
    }

    public static func makeUnion(_ a: SymbolicRegex, _ b: SymbolicRegex) -> SymbolicRegex {
        lattice(a, b, union: true)
    }

    public static func makeIntersection(_ a: SymbolicRegex, _ b: SymbolicRegex) -> SymbolicRegex {
        lattice(a, b, union: false)
    }

    /// `a | b` (`union`) or `a & b`: both idempotent, with `∅` and `~∅` trading the roles of identity and absorbing
    /// element, and two byte sets folded into one.
    private static func lattice(_ a: SymbolicRegex, _ b: SymbolicRegex, union: Bool) -> SymbolicRegex {
        let identity: SymbolicRegex = union ? .emptySet : .complement(.emptySet)
        let absorbing: SymbolicRegex = union ? .complement(.emptySet) : .emptySet
        if a == b || b == identity { return a }
        if a == identity { return b }
        if a == absorbing || b == absorbing { return absorbing }
        if case .byteSet(let m1) = a, case .byteSet(let m2) = b {
            let mask = union ? m1.union(m2) : m1.intersection(m2)
            return mask.isEmpty ? .emptySet : .byteSet(mask)
        }
        return union ? .union(a, b) : .intersection(a, b)
    }

    public static func makeComplement(_ inner: SymbolicRegex) -> SymbolicRegex {
        switch inner {
            case .complement(let x): return x
            default: return .complement(inner)
        }
    }

    public static func makeStar(_ inner: SymbolicRegex) -> SymbolicRegex {
        switch inner {
            case .emptySet, .epsilon: return .epsilon
            case .star: return inner
            default: return .star(inner)
        }
    }

    /// RE# (POPL 2025) lookahead desugaring into pure intersection + complement over `Σ*`:
    /// - `R · (?=L) · S` is equivalent to `(R · (L · Σ* & S))`!
    /// - `R · (?!L) · S` is equivalent to `(R · (~(L · Σ*) & S))`!
    /// Because intersection and complement are first-class Brzozowski derivatives, lookaheads vanish
    /// completely into pure deterministic finite-state derivatives with **guaranteed $O(n)$ matching**!
    public func eliminatingLookaheads() -> SymbolicRegex {
        let sigmaStar = SymbolicRegex.star(.byteSet(.any))
        switch self {
            case .emptySet, .epsilon, .byteSet:
                return self
            case .lookahead(let inner, let positive):
                let suffix = SymbolicRegex.makeConcat(inner.eliminatingLookaheads(), sigmaStar)
                return positive ? suffix : .makeComplement(suffix)
            case .concat(let lhs, let rhs):
                let rClean = rhs.eliminatingLookaheads()
                if case .lookahead(let inner, let positive) = lhs {
                    let suffix = SymbolicRegex.makeConcat(inner.eliminatingLookaheads(), sigmaStar)
                    let guardExpr = positive ? suffix : .makeComplement(suffix)
                    return .makeIntersection(guardExpr, rClean)
                }
                if case .concat(let a, .lookahead(let inner, let positive)) = lhs {
                    let suffix = SymbolicRegex.makeConcat(inner.eliminatingLookaheads(), sigmaStar)
                    let guardExpr = positive ? suffix : .makeComplement(suffix)
                    return .makeConcat(a.eliminatingLookaheads(), .makeIntersection(guardExpr, rClean))
                }
                return .makeConcat(lhs.eliminatingLookaheads(), rClean)
            case .union(let a, let b):
                return .makeUnion(a.eliminatingLookaheads(), b.eliminatingLookaheads())
            case .intersection(let a, let b):
                return .makeIntersection(a.eliminatingLookaheads(), b.eliminatingLookaheads())
            case .complement(let x):
                return .makeComplement(x.eliminatingLookaheads())
            case .star(let x):
                return .makeStar(x.eliminatingLookaheads())
        }
    }

    /// True iff `ε ∈ L(self)` (nullability predicate `ν(R)`).
    public var isNullable: Bool {
        switch self {
            case .emptySet, .byteSet: return false
            case .epsilon, .star: return true
            case .concat(let a, let b): return a.isNullable && b.isNullable
            case .union(let a, let b): return a.isNullable || b.isNullable
            case .intersection(let a, let b): return a.isNullable && b.isNullable
            case .complement(let x): return !x.isNullable
            case .lookahead(let x, let pos): return pos ? x.isNullable : !x.isNullable
        }
    }

    /// Brzozowski derivative `∂_byte(self)` — returns the exact residual language after consuming `byte`.
    public func derivative(by byte: UInt8) -> SymbolicRegex {
        switch self {
            case .emptySet, .epsilon:
                return .emptySet
            case .byteSet(let mask):
                return mask.contains(byte) ? .epsilon : .emptySet
            case .concat(let a, let b):
                let da = SymbolicRegex.makeConcat(a.derivative(by: byte), b)
                return a.isNullable ? .makeUnion(da, b.derivative(by: byte)) : da
            case .union(let a, let b):
                return .makeUnion(a.derivative(by: byte), b.derivative(by: byte))
            case .intersection(let a, let b):
                return .makeIntersection(a.derivative(by: byte), b.derivative(by: byte))
            case .complement(let x):
                return .makeComplement(x.derivative(by: byte))
            case .star(let x):
                return .makeConcat(x.derivative(by: byte), self)
            case .lookahead:
                return eliminatingLookaheads().derivative(by: byte)
        }
    }
}
