import SQLite3
import Testing
@testable import OpenCast

@Suite("Episode search query compiler")
struct EpisodeSearchQueryCompilerTests {
    @Test("Hostile FTS syntax is reduced to quoted literals")
    func hostileSyntaxIsReducedToQuotedLiterals() throws {
        let compiled = try #require(
            EpisodeSearchQueryCompiler.compile(
                "\"OR\" NEAR(5) *",
                mode: .fullText
            )
        )
        let exact = try #require(compiled.primaryChannels.first)

        #expect(exact.matchExpression.contains("\"or\""))
        #expect(exact.matchExpression.contains("\"near\""))
        #expect(exact.matchExpression.contains("\"5\""))
        #expect(!exact.matchExpression.contains("NEAR("))
        #expect(!exact.matchExpression.contains("\"OR\""))
    }

    @Test("Only an unfinished final token receives prefix syntax")
    func onlyUnfinishedFinalTokenReceivesPrefixSyntax() throws {
        let incremental = try #require(
            EpisodeSearchQueryCompiler.compile(
                "orchard midn",
                mode: .episodes
            )
        )
        let prefix = try #require(
            incremental.primaryChannels.first { $0.kind == .prefix }
        )
        #expect(prefix.matchExpression.contains("\"orchard\""))
        #expect(prefix.matchExpression.contains("\"midn\"*"))
        #expect(!prefix.matchExpression.contains("\"orchard\"*"))

        let completed = try #require(
            EpisodeSearchQueryCompiler.compile(
                "orchard midn ",
                mode: .episodes
            )
        )
        #expect(!completed.primaryChannels.contains { $0.kind == .prefix })
    }

    @Test("Short full-text queries remain in visible fields")
    func shortFullTextQueriesRemainVisibleOnly() throws {
        let short = try #require(
            EpisodeSearchQueryCompiler.compile("ai", mode: .fullText)
        )
        #expect(short.primaryChannels[0].matchExpression.contains("{title podcast_title}"))
        #expect(!short.primaryChannels[0].matchExpression.contains("summary"))

        let topical = try #require(
            EpisodeSearchQueryCompiler.compile("coral", mode: .fullText)
        )
        #expect(topical.primaryChannels[0].matchExpression.contains("summary show_notes"))
    }

    @Test("Relaxation requires all but one term after two tokens")
    func relaxedMinimumShouldMatch() throws {
        let compiled = try #require(
            EpisodeSearchQueryCompiler.compile(
                "drop table episode cache",
                mode: .episodes
            )
        )
        let relaxed = try #require(compiled.relaxedChannel)

        #expect(relaxed.matchExpression.contains("\"drop\" AND \"table\" AND \"episode\""))
        #expect(relaxed.matchExpression.contains(" OR "))
        #expect(!relaxed.matchExpression.contains("\"drop\" OR \"table\" OR"))
    }

    @Test("Empty and very long input stay bounded")
    func emptyAndVeryLongInputStayBounded() throws {
        #expect(
            EpisodeSearchQueryCompiler.compile(
                " \n\t—_!? ",
                mode: .fullText
            ) == nil
        )

        let query = (0..<2_000)
            .map { "token\($0)" }
            .joined(separator: " ")
        let compiled = try #require(
            EpisodeSearchQueryCompiler.compile(query, mode: .fullText)
        )

        #expect(compiled.tokens.count == 12)
        #expect(compiled.tokens.last == "token11")
        #expect(
            compiled.primaryChannels.allSatisfy {
                $0.matchExpression.count < 1_000
            }
        )
    }

    @Test(
        "Every compiled literal is one index token",
        arguments: [
            "हिन्दी समाचार", "বাংলা সংবাদ", "தமிழ் செய்திகள்", "ภาษาไทย ข่าว",
            "שָׁלוֹם עוֹלָם", "مُحَمَّد", "می\u{200C}خواهم", "क्\u{200D}ष",
            "café", "cafe\u{301}", "IŞIK ışık", "中文播客", "プログラミング か\u{3099}",
            "葛\u{E0100}飾", "▶\u{FE0F}Episode 1\u{FE0F}\u{20E3}", "a\u{20DD}b", "xⒶy",
            "\u{0D4E}-a", "Подкаст й ё", "Ελλάδα",
        ]
    )
    func compiledLiteralsAreSingleIndexTokens(query: String) throws {
        var handle: OpaquePointer?
        try #require(sqlite3_open(":memory:", &handle) == SQLITE_OK)
        let db = try #require(handle)
        defer { sqlite3_close_v2(db) }
        try SQLiteEpisodeSearchIndex.ensureSchema(in: db)
        try LocalCacheSQLite.run(
            "INSERT INTO episode_search_fts (rowid, title) VALUES (1, ?)",
            operation: "test insert",
            db: db
        ) { statement in
            try LocalCacheSQLite.bind(
                SearchTextNormalization.canonicalSearchText(query),
                at: 1,
                statement: statement,
                db: db,
                operation: "test insert"
            )
        }

        let compiled = try #require(
            EpisodeSearchQueryCompiler.compile(query, mode: .fullText)
        )
        let channels = compiled.primaryChannels
            + [compiled.relaxedChannel].compactMap { $0 }
        for channel in channels {
            var rowIDs: [Int] = []
            try LocalCacheSQLite.query(
                "SELECT rowid FROM episode_search_fts WHERE episode_search_fts MATCH ?",
                operation: "test query",
                db: db,
                bindings: { statement in
                    try LocalCacheSQLite.bind(
                        channel.matchExpression,
                        at: 1,
                        statement: statement,
                        db: db,
                        operation: "test query"
                    )
                }
            ) { statement in
                rowIDs.append(Int(sqlite3_column_int64(statement, 0)))
            }
            #expect(rowIDs == [1], "\(channel.kind): \(channel.matchExpression)")
        }
    }
}
