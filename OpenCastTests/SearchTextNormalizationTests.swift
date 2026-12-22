import Foundation
import Testing
@testable import OpenCast

@Suite("Search token normalization")
struct SearchTextNormalizationTests {
    @Test(
        "ASCII tokenization agrees with Unicode character classification",
        arguments: [
            ("AbC123 DeF456\r\nGHI", ["abc123", "def456", "ghi"]),
            ("/0 9: @A Z[ `a z{", ["0", "9", "a", "z", "a", "z"]),
            ("snake_case\u{0}tab\there", ["snake", "case", "tab", "here"]),
        ]
    )
    func asciiTokenizationPreservesWordBoundaries(text: String, expected: [String]) {
        #expect(SearchTextNormalization.searchTokens(in: text) == expected)
    }

    @Test("Unicode words retain folding and grapheme boundaries")
    func unicodeTokenizationPreservesSearchSemantics() {
        #expect(SearchTextNormalization.searchTokens(in: "CAFÉ Cafe\u{301} IŞIK ışık ＡＢＣ１２３")
            == ["cafe", "cafe", "isik", "isik", "abc123"])
        #expect(SearchTextNormalization.searchTokens(in: "hello👩‍💻world 中文 ١٢٣")
            == ["hello", "world", "中文", "١٢٣"])
    }

    @Test(
        "Words keep combining marks and lose scalars the index splits on",
        arguments: [
            ("हिन्दी समाचार", ["हिन्दी", "समाचार"]),
            ("שָׁלוֹם مُحَمَّد", ["שָׁלוֹם", "مُحَمَّد"]),
            // ZWNJ separates a Persian compound; ZWJ only shapes a conjunct.
            ("می\u{200C}خواهم", ["می", "خواهم"]),
            ("क्\u{200D}ष", ["क्ष"]),
            ("葛\u{E0100}飾", ["葛飾"]),
            ("▶\u{FE0F}Episode 1\u{FE0F}\u{20E3}", ["episode", "1"]),
            // U+0D4E joins the following hyphen into one "letter" cluster.
            ("\u{0D4E}-a", ["\u{0D4E}", "a"]),
        ]
    )
    func combiningMarksAndInvisibleScalars(text: String, expected: [String]) {
        #expect(SearchTextNormalization.searchTokens(in: text) == expected)
    }

    @Test("Canonically equivalent spellings produce identical bytes")
    func canonicallyEquivalentSpellingsConverge() {
        let composed = SearchTextNormalization.canonicalSearchText("\u{0958}लम が")
        let decomposed = SearchTextNormalization.canonicalSearchText("\u{0915}\u{093C}लम か\u{3099}")
        #expect(Array(composed.utf8) == Array(decomposed.utf8))
    }
}
