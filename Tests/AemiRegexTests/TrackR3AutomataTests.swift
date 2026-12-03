import AemiRegex
import Testing

@Suite("Track R3: Glushkov Bit-Parallel NFA & RE# (POPL 2025) Symbolic Derivatives")
struct TrackR3AutomataTests {
    @Test func `BitParallelNFA Shift-Or matches byte-class concatenations in O(n)`() throws {
        let nfa = try #require(
            BitParallelNFA(concatenation: [
                Array("a".utf8),
                Array("0123456789".utf8),
                Array("z".utf8)
            ])
        )
        #expect(nfa.containsMatch(in: Array("prefix a7z suffix".utf8)))
        #expect(!nfa.containsMatch(in: Array("prefix aXz suffix".utf8)))
        #expect(nfa.wholeMatch(Array("a0z".utf8)))
        #expect(!nfa.wholeMatch(Array("a0z!".utf8)))
    }

    @Test func `SymbolicRegexMatcher supports intersection, complement, and linear-time lookahead`() {
        let sigmaStar = SymbolicRegex.star(.byteSet(.any))
        let digit = SymbolicRegex.byteSet(.init(bytes: Array("0123456789".utf8)))
        let hasDigit = SymbolicRegex.makeConcat(sigmaStar, .makeConcat(digit, sigmaStar))
        let noBad = SymbolicRegex.makeComplement(
            .makeConcat(sigmaStar, .makeConcat(.literal("bad"), sigmaStar))
        )
        let policy = SymbolicRegex.makeIntersection(hasDigit, noBad)

        var matcher = SymbolicRegexMatcher(policy)
        let ok = matcher.wholeMatch("hello42world")
        let noDigit = matcher.wholeMatch("helloworld")
        let hasBad = matcher.wholeMatch("bad42world")
        #expect(ok && !noDigit && !hasBad)

        // Positive lookahead `(a+)+(?=b)b` on ReDoS-inducing input `"aaaa...a!"` (10,000 'a's!)
        let a = SymbolicRegex.byteSet(.init(byte: 0x61))
        let b = SymbolicRegex.byteSet(.init(byte: 0x62))
        let evilLookahead = SymbolicRegex.makeConcat(
            .plus(.plus(a)),
            .makeConcat(.lookahead(b, positive: true), b)
        )
        var reSharp = SymbolicRegexMatcher(evilLookahead)
        let rGood = reSharp.wholeMatch("aaaaab")
        let rBomb = reSharp.wholeMatch(String(repeating: "a", count: 10_000) + "!")
        #expect(rGood && !rBomb)

        // Negative lookahead: `(?!admin)[a-z]+`
        let lower = SymbolicRegex.byteSet(.init(bytes: Array("abcdefghijklmnopqrstuvwxyz".utf8)))
        let notAdmin = SymbolicRegex.makeConcat(.lookahead(.literal("admin"), positive: false), .plus(lower))
        var negMatcher = SymbolicRegexMatcher(notAdmin)
        let nAlice = negMatcher.wholeMatch("alice")
        let nAdmin = negMatcher.wholeMatch("administrator")
        #expect(nAlice && !nAdmin)
    }
}
