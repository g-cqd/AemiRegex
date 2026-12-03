import AemiRegex
import Testing

@Suite struct SymbolicRegexMatcherCapTests {
    /// `(a|b)* a (a|b){6}`: the 7th byte from the end is `a`, which a DFA needs 2^7 states to know. Built per test,
    /// not held in a `static let`: an indirect enum's box pointer carries case bits, so LeakSanitizer does not see a
    /// global holding it and reports the tree as leaked.
    private static func seventhFromEnd() -> SymbolicRegex {
        let a = SymbolicRegex.byteSet(.init(byte: 0x61))
        let either = SymbolicRegex.byteSet(.init(bytes: Array("ab".utf8)))
        let tail = (0 ..< 6).reduce(SymbolicRegex.epsilon) { rest, _ in .makeConcat(either, rest) }
        return .makeConcat(.makeStar(either), .makeConcat(a, tail))
    }

    @Test func `a matcher whose state cache fills up gives the answers an unbounded one gives`() {
        var bounded = SymbolicRegexMatcher(Self.seventhFromEnd(), maxStates: 16)
        var unbounded = SymbolicRegexMatcher(Self.seventhFromEnd(), maxStates: 1 << 16)
        var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
        var matched = 0
        for length in 0 ..< 400 {
            var text: [UInt8] = []
            for _ in 0 ..< (length % 40) {
                seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                text.append(seed >> 63 == 0 ? 0x61 : 0x62)
            }
            let expected = text.count >= 7 && text[text.count - 7] == 0x61
            let exact = unbounded.wholeMatch(text)
            let capped = bounded.wholeMatch(text)
            #expect(exact == expected)
            #expect(capped == expected, "\(String(decoding: text, as: UTF8.self))")
            if expected { matched += 1 }
        }
        #expect(matched > 50)
    }

    @Test func `the String overload reads the same bytes as the array one`() {
        var matcher = SymbolicRegexMatcher(Self.seventhFromEnd())
        let fromString = matcher.wholeMatch("abbbbbbb")
        let fromBytes = matcher.wholeMatch(Array("abbbbbbb".utf8))
        let seventh = matcher.wholeMatch("abbbbbb")
        let none = matcher.wholeMatch("bbbbbbb")
        #expect(fromString == fromBytes && seventh && !none)
    }
}
