import Foundation

nonisolated enum SearchTextNormalization {
    private static let foldingLocale = Locale(identifier: "en_US_POSIX")

    static func normalize(_ text: String) -> String {
        // ASCII has no diacritics, width variants or dotless I, so this path skips a
        // locale-folding allocation per word without changing the result.
        if text.utf8.allSatisfy({ $0 < 0x80 }) { return text.lowercased() }
        // Locale-invariant folding maps "IŞIK" to "isik" but leaves "ışık" as "ısık"; folding
        // the dotless ı as well makes both casings converge in every locale.
        return text.folding(
            options: [.diacriticInsensitive, .widthInsensitive],
            locale: foldingLocale
        )
        .lowercased()
        .replacing("ı", with: "i")
    }

    static func searchTokens(in text: String) -> [String] {
        // ASCII fast path: no grapheme or property lookups per character in large catalogs.
        if text.utf8.allSatisfy({ $0 < 0x80 }) {
            return text.utf8.split { byte in
                !((byte >= 65 && byte <= 90) || (byte >= 97 && byte <= 122)
                    || (byte >= 48 && byte <= 57))
            }.map { String(decoding: $0, as: UTF8.self).lowercased() }
        }
        // FTS5 compares bytes, so canonically equivalent spellings must become one.
        return text.precomposedStringWithCanonicalMapping
            .split { !$0.isLetter && !$0.isNumber }
            .flatMap { indexableTokens(in: normalize(String($0))) }
    }

    /// `Character.isLetter` looks only at a cluster's first scalar, so a word can still hold
    /// scalars the FTS tokenizer splits on, and `detail = column` rejects the resulting phrase.
    /// Every scalar kept here is a token character of `SQLiteEpisodeSearchIndex.tokenizer`.
    private static func indexableTokens(in word: String) -> [String] {
        // An ASCII word is already letters and digits only.
        if word.utf8.allSatisfy({ $0 < 0x80 }) { return [word] }
        return word.unicodeScalars
            .filter { scalar in
                // Joiners and variation selectors only change rendering. ZWNJ is the exception:
                // Persian puts it between the parts of a compound, so it separates words.
                scalar == "\u{200C}"
                    || !(scalar.properties.isDefaultIgnorableCodePoint
                        || scalar.properties.generalCategory == .enclosingMark)
            }
            .split { !isTokenScalar($0) }
            .map { String($0) }
    }

    private static func isTokenScalar(_ scalar: Unicode.Scalar) -> Bool {
        let properties = scalar.properties
        return properties.isAlphabetic
            || properties.numericType != nil
            || properties.generalCategory == .nonspacingMark
            || properties.generalCategory == .spacingMark
    }

    static func uniqueSearchTokens(in text: String) -> [String] {
        var seen: Set<String> = []
        return searchTokens(in: text).filter { seen.insert($0).inserted }
    }

    static func canonicalSearchText(_ text: String) -> String {
        searchTokens(in: text).joined(separator: " ")
    }
}
