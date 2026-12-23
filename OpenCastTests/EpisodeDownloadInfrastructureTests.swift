import Foundation
import OpenCastCore
import OpenCastTranscription
import os
import Testing
@testable import OpenCast

@MainActor
@Suite("Episode download infrastructure", .serialized)
struct EpisodeDownloadInfrastructureTests {
    @Test("URLSession downloader appends ranges and restarts safely")
    func urlSessionDownloaderRangeBehavior() async throws {
        let baseDirectory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: baseDirectory) }
        let configuration = OpenCastURLSessionFactory.downloadConfiguration()
        configuration.protocolClasses = [EpisodeDownloadTestURLProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let downloader = URLSessionEpisodeAudioDownloader(session: session)
        let sourceURL = try #require(URL(string: "https://example.com/episode.mp3"))

        let appendURL = baseDirectory.appending(path: "append.partial")
        try Data("abc".utf8).write(to: appendURL)
        EpisodeDownloadTestURLProtocol.configure(stubs: [
            (
                statusCode: 206,
                headers: [
                    "Content-Range": "bytes 3-5/6",
                    "ETag": "\"version-1\"",
                ],
                body: Data("def".utf8)
            ),
        ])
        var appendMetadata: EpisodeDownloadResponseMetadata?
        var appendProgress: (Int64, Int64?)?

        try await downloader.download(
            from: sourceURL,
            to: appendURL,
            resume: EpisodeDownloadResumeContext(
                offset: 3,
                entityTag: "\"version-1\"",
                lastModified: nil
            ),
            onResponseMetadata: { appendMetadata = $0 },
            progress: { appendProgress = ($0, $1) }
        )

        let appendRequest = try #require(EpisodeDownloadTestURLProtocol.requests.first)
        #expect(appendRequest.value(forHTTPHeaderField: "Accept-Encoding") == "identity")
        #expect(appendRequest.value(forHTTPHeaderField: "User-Agent") == OpenCastMediaRequestProfile.userAgent)
        #expect(OpenCastMediaRequestProfile.userAgent != OpenCastURLSessionFactory.userAgent)
        #expect(OpenCastMediaRequestProfile.userAgent.hasSuffix("/\(OpenCastMediaRequestProfile.version)"))
        #expect(!OpenCastMediaRequestProfile.userAgent.contains("://"))
        #expect(appendRequest.value(forHTTPHeaderField: "Range") == "bytes=3-")
        #expect(appendRequest.value(forHTTPHeaderField: "If-Range") == "\"version-1\"")
        #expect(appendMetadata?.entityTag == "\"version-1\"")
        #expect(appendProgress?.0 == 6)
        #expect(appendProgress?.1 == 6)
        #expect(try Data(contentsOf: appendURL) == Data("abcdef".utf8))

        let encodedURL = baseDirectory.appending(path: "encoded.partial")
        let encodedPartial = Data("abc".utf8)
        try encodedPartial.write(to: encodedURL)
        EpisodeDownloadTestURLProtocol.configure(stubs: [
            (
                statusCode: 206,
                headers: [
                    "Content-Encoding": "gzip",
                    "Content-Range": "bytes 3-5/6",
                ],
                body: Data("def".utf8)
            ),
        ])

        do {
            try await downloader.download(
                from: sourceURL,
                to: encodedURL,
                resume: EpisodeDownloadResumeContext(
                    offset: 3,
                    entityTag: "\"version-1\"",
                    lastModified: nil
                ),
                onResponseMetadata: { _ in },
                progress: { _, _ in }
            )
            Issue.record("Expected a content-coded range response to fail.")
        } catch EpisodeDownloadError.unsupportedContentEncoding {
        } catch {
            Issue.record("Expected unsupported content encoding, got \(error).")
        }

        let encodedRequest = try #require(EpisodeDownloadTestURLProtocol.requests.first)
        #expect(encodedRequest.value(forHTTPHeaderField: "Accept-Encoding") == "identity")
        #expect(try Data(contentsOf: encodedURL) == encodedPartial)

        let restartURL = baseDirectory.appending(path: "restart.partial")
        try Data("stale".utf8).write(to: restartURL)
        EpisodeDownloadTestURLProtocol.configure(stubs: [
            (
                statusCode: 200,
                headers: ["Content-Length": "5"],
                body: Data("fresh".utf8)
            ),
        ])

        try await downloader.download(
            from: sourceURL,
            to: restartURL,
            resume: EpisodeDownloadResumeContext(
                offset: 5,
                entityTag: nil,
                lastModified: "Wed, 01 Jul 2026 12:00:00 GMT"
            ),
            onResponseMetadata: { _ in },
            progress: { _, _ in }
        )

        let restartRequest = try #require(EpisodeDownloadTestURLProtocol.requests.first)
        #expect(restartRequest.value(forHTTPHeaderField: "Range") == "bytes=5-")
        #expect(
            restartRequest.value(forHTTPHeaderField: "If-Range")
                == "Wed, 01 Jul 2026 12:00:00 GMT"
        )
        #expect(try Data(contentsOf: restartURL) == Data("fresh".utf8))

        let unvalidatedURL = baseDirectory.appending(path: "unvalidated.partial")
        try Data("stale".utf8).write(to: unvalidatedURL)
        EpisodeDownloadTestURLProtocol.configure(stubs: [
            (
                statusCode: 200,
                headers: ["Content-Length": "5"],
                body: Data("fresh".utf8)
            ),
        ])

        try await downloader.download(
            from: sourceURL,
            to: unvalidatedURL,
            resume: EpisodeDownloadResumeContext(
                offset: 5,
                entityTag: nil,
                lastModified: nil
            ),
            onResponseMetadata: { _ in },
            progress: { _, _ in }
        )

        let unvalidatedRequest = try #require(EpisodeDownloadTestURLProtocol.requests.first)
        #expect(unvalidatedRequest.value(forHTTPHeaderField: "Range") == nil)
        #expect(unvalidatedRequest.value(forHTTPHeaderField: "If-Range") == nil)
        #expect(try Data(contentsOf: unvalidatedURL) == Data("fresh".utf8))

        let weakValidatorURL = baseDirectory.appending(path: "weak-validator.partial")
        try Data("stale".utf8).write(to: weakValidatorURL)
        EpisodeDownloadTestURLProtocol.configure(stubs: [
            (
                statusCode: 200,
                headers: ["Content-Length": "5"],
                body: Data("fresh".utf8)
            ),
        ])

        try await downloader.download(
            from: sourceURL,
            to: weakValidatorURL,
            resume: EpisodeDownloadResumeContext(
                offset: 5,
                entityTag: "W/\"weak-version\"",
                lastModified: "Wed, 01 Jul 2026 12:00:00 GMT"
            ),
            onResponseMetadata: { _ in },
            progress: { _, _ in }
        )

        let weakValidatorRequest = try #require(EpisodeDownloadTestURLProtocol.requests.first)
        #expect(weakValidatorRequest.value(forHTTPHeaderField: "Range") == "bytes=5-")
        #expect(
            weakValidatorRequest.value(forHTTPHeaderField: "If-Range")
                == "Wed, 01 Jul 2026 12:00:00 GMT"
        )

        let shortRangeURL = baseDirectory.appending(path: "short-range.partial")
        try Data("abc".utf8).write(to: shortRangeURL)
        EpisodeDownloadTestURLProtocol.configure(stubs: [
            (
                statusCode: 206,
                headers: ["Content-Range": "bytes 3-5/6"],
                body: Data("de".utf8)
            ),
        ])

        do {
            try await downloader.download(
                from: sourceURL,
                to: shortRangeURL,
                resume: EpisodeDownloadResumeContext(
                    offset: 3,
                    entityTag: "\"version-1\"",
                    lastModified: nil
                ),
                onResponseMetadata: { _ in },
                progress: { _, _ in }
            )
            Issue.record("Expected a short range response to fail.")
        } catch EpisodeDownloadError.interrupted {
        } catch {
            Issue.record("Expected interrupted download, got \(error).")
        }

        let retryURL = baseDirectory.appending(path: "retry.partial")
        try Data("abc".utf8).write(to: retryURL)
        EpisodeDownloadTestURLProtocol.configure(stubs: [
            (
                statusCode: 416,
                headers: ["Content-Range": "bytes */6"],
                body: Data()
            ),
            (
                statusCode: 200,
                headers: ["Content-Length": "6"],
                body: Data("abcdef".utf8)
            ),
        ])

        try await downloader.download(
            from: sourceURL,
            to: retryURL,
            resume: EpisodeDownloadResumeContext(
                offset: 3,
                entityTag: "\"version-1\"",
                lastModified: nil
            ),
            onResponseMetadata: { _ in },
            progress: { _, _ in }
        )

        let retryRequests = EpisodeDownloadTestURLProtocol.requests
        try #require(retryRequests.count == 2)
        #expect(
            retryRequests[0].value(forHTTPHeaderField: "Range") == "bytes=3-"
        )
        #expect(retryRequests[1].value(forHTTPHeaderField: "Range") == nil)
        #expect(try Data(contentsOf: retryURL) == Data("abcdef".utf8))

        let cancellationURL = baseDirectory.appending(path: "cancellation.partial")
        let cancellationBody = Data(repeating: 0x61, count: 64 * 1_024)
        EpisodeDownloadTestURLProtocol.configure(
            stubs: [
                (
                    statusCode: 200,
                    headers: ["Content-Length": "\(cancellationBody.count * 2)"],
                    body: cancellationBody
                ),
            ],
            finishesResponses: false
        )
        var cancellationProgress: Int64 = 0
        let cancellationTask = Task {
            try await downloader.download(
                from: sourceURL,
                to: cancellationURL,
                resume: nil,
                onResponseMetadata: { _ in },
                progress: { bytesReceived, _ in
                    cancellationProgress = bytesReceived
                }
            )
        }
        defer { cancellationTask.cancel() }

        let progressDeadline = ContinuousClock.now + .seconds(60)
        while cancellationProgress < Int64(cancellationBody.count), ContinuousClock.now < progressDeadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(cancellationProgress == Int64(cancellationBody.count))
        cancellationTask.cancel()
        do {
            try await cancellationTask.value
            Issue.record("Expected the suspended URLSession download to be cancelled.")
        } catch is CancellationError {
        } catch {
            Issue.record("Expected CancellationError, got \(error).")
        }
        #expect(try Data(contentsOf: cancellationURL) == cancellationBody)

        let metadataRaceURL = baseDirectory.appending(path: "metadata-race.partial")
        try Data("old-version-prefix".utf8).write(to: metadataRaceURL)
        EpisodeDownloadTestURLProtocol.configure(stubs: [
            (
                statusCode: 200,
                headers: [
                    "Content-Length": "8",
                    "ETag": "\"version-2\"",
                ],
                body: Data("new-body".utf8)
            ),
        ])
        let metadataRaceTask = Task {
            try await downloader.download(
                from: sourceURL,
                to: metadataRaceURL,
                resume: EpisodeDownloadResumeContext(
                    offset: Int64(Data("old-version-prefix".utf8).count),
                    entityTag: "\"version-1\"",
                    lastModified: nil
                ),
                onResponseMetadata: { _ in
                    withUnsafeCurrentTask { task in
                        task?.cancel()
                    }
                },
                progress: { _, _ in }
            )
        }

        do {
            try await metadataRaceTask.value
            Issue.record("Expected cancellation during restart metadata publication.")
        } catch is CancellationError {
        } catch {
            Issue.record("Expected CancellationError, got \(error).")
        }
        #expect(try Data(contentsOf: metadataRaceURL).isEmpty)
    }

    @Test("URLSession downloader coalesces rapid network progress")
    func urlSessionDownloaderCoalescesRapidProgress() async throws {
        let baseDirectory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: baseDirectory) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [EpisodeDownloadTestURLProtocol.self]
        let downloader = URLSessionEpisodeAudioDownloader(configuration: configuration)
        let sourceURL = try #require(URL(string: "https://example.com/large-episode.mp3"))
        let destinationURL = baseDirectory.appending(path: "large-episode.partial")
        let body = Data(repeating: 0x5A, count: 4 * 1_024 * 1_024)
        EpisodeDownloadTestURLProtocol.configure(
            stubs: [(
                statusCode: 200,
                headers: ["Content-Length": body.count.description],
                body: body
            )],
            deliveryChunkByteCount: 1_024
        )
        var progressEvents: [(Int64, Int64?)] = []

        try await downloader.download(
            from: sourceURL,
            to: destinationURL,
            resume: nil,
            onResponseMetadata: { _ in },
            progress: { progressEvents.append(($0, $1)) }
        )

        #expect(progressEvents.count < 16)
        #expect(progressEvents.last?.0 == Int64(body.count))
        #expect(progressEvents.last?.1 == Int64(body.count))
        #expect(try Data(contentsOf: destinationURL) == body)
    }

    @Test("Response metadata carries the Content-Disposition filename only when the header is sent")
    func delegateCapturesFormatHints() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = try #require(URL(string: "https://example.com/get/abc"))

        let named = try await deliveredMetadata(
            for: try #require(HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: [
                    "Content-Length": "6",
                    "Content-Disposition": "attachment; filename=\"a.m4a\"",
                    "Content-Type": "application/json",
                ]
            )),
            in: directory
        )
        #expect(named?.suggestedFilename == "a.m4a")
        #expect(named?.mimeType == "application/json")

        let unnamed = try await deliveredMetadata(
            for: try #require(HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Length": "6", "Content-Type": "audio/mpeg"]
            )),
            in: directory
        )
        #expect(unnamed?.suggestedFilename == nil)
        #expect(unnamed?.mimeType == "audio/mpeg")

        let resumed = try await deliveredMetadata(
            for: try #require(HTTPURLResponse(
                url: url,
                statusCode: 206,
                httpVersion: nil,
                headerFields: [
                    "Content-Range": "bytes 3-5/6",
                    "Content-Disposition": "attachment; filename=\"b.mp3\"",
                ]
            )),
            resumeOffset: 3,
            in: directory
        )
        #expect(resumed?.suggestedFilename == "b.mp3")
        #expect(resumed?.entityTag == "\"version-1\"")
    }

    @Test("Settled path names an extension-less download after its bytes, then its response")
    func settledPathNamesExtensionlessDownloads() throws {
        let baseDirectory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: baseDirectory) }
        let fileStore = EpisodeDownloadFileStore(baseDirectory: baseDirectory)
        try fileStore.prepareDownloadsDirectory()
        let fileURL = fileStore.temporaryFileURL(episodeID: "settle", token: "token")
        let extensionlessURL = try #require(URL(string: "https://example.com/get/abc?file=track.mp3"))
        let phpURL = try #require(URL(string: "https://example.com/feed/episode.php"))
        let mp3URL = try #require(URL(string: "https://example.com/episode.mp3"))
        func settledExtension(
            _ header: Data,
            sourceURL: URL? = nil,
            suggestedFilename: String? = nil,
            mimeType: String? = nil
        ) throws -> String {
            try (header + Data(repeating: 0x00, count: 16)).write(to: fileURL)
            let relativePath = fileStore.settledRelativePath(
                episodeID: "settle",
                sourceAudioURL: sourceURL ?? extensionlessURL,
                responseMetadata: EpisodeDownloadResponseMetadata(
                    entityTag: nil,
                    lastModified: nil,
                    suggestedFilename: suggestedFilename,
                    mimeType: mimeType
                ),
                fileURL: fileURL
            )
            #expect(relativePath.hasPrefix("\(EpisodeDownloadFileStore.directoryName)/settle."))
            return URL(filePath: relativePath).pathExtension
        }
        let fixtures = EpisodeDownloadAudioFixtures.self
        let taggedMP3 = fixtures.taggedMP3
        let taggedADTS = fixtures.id3Tagged(fixtures.adtsFrameHeader)
        let mpeg4 = Data([0x00, 0x00, 0x00, 0x20] + Array("ftypM4A ".utf8))
        let unrecognized = Data([0x12, 0x34, 0x56, 0x78])
        // "ID3" with an invalid version byte: not a tag, so it proves nothing.
        let malformedTag = Data("ID3".utf8) + Data([0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00])

        #expect(try settledExtension(Data(fixtures.mpegFrameHeader)) == "mp3")
        #expect(try settledExtension(Data(fixtures.adtsFrameHeader)) == "aac")
        #expect(try settledExtension(taggedMP3) == "mp3")
        #expect(try settledExtension(taggedADTS) == "aac")
        #expect(try settledExtension(fixtures.id3Tagged(fixtures.mpegFrameHeader, bodyByteCount: 20_000)) == "mp3")
        #expect(try settledExtension(fixtures.id3Tagged(fixtures.adtsFrameHeader, trailingPadding: 300)) == "aac")
        #expect(try settledExtension(mpeg4) == "m4a")
        #expect(try settledExtension(Data("OggS".utf8)) == "ogg")
        #expect(try settledExtension(Data("RIFF".utf8) + Data([0x24, 0, 0, 0]) + Data("WAVE".utf8)) == "wav")
        #expect(try settledExtension(Data("fLaC".utf8)) == "flac")
        #expect(try settledExtension(Data("FORM".utf8) + Data([0, 0, 0, 0]) + Data("AIFF".utf8)) == "aiff")
        #expect(try settledExtension(Data("caff".utf8)) == "caf")
        #expect(try settledExtension(unrecognized) == EpisodeDownloadFileStore.fallbackExtension)
        #expect(try settledExtension(unrecognized, suggestedFilename: "x.m4a", mimeType: "application/json") == "m4a")
        #expect(try settledExtension(unrecognized, mimeType: "audio/mpeg") == "mp3")
        #expect(try settledExtension(unrecognized, mimeType: "audio/x-m4a") == "m4a")
        #expect(try settledExtension(unrecognized, mimeType: "audio/mp4; codecs=mp4a.40.2") == "m4a")
        #expect(try settledExtension(unrecognized, suggestedFilename: "x.json", mimeType: "application/json")
            == EpisodeDownloadFileStore.fallbackExtension)
        #expect(try settledExtension(malformedTag) == EpisodeDownloadFileStore.fallbackExtension)
        #expect(try settledExtension(malformedTag, mimeType: "audio/aac") == "aac")
        #expect(try settledExtension(taggedMP3, sourceURL: phpURL) == "mp3")
        #expect(try settledExtension(mpeg4, sourceURL: mp3URL) == "mp3")
        #expect(try settledExtension(taggedMP3, suggestedFilename: "x.m4a") == "mp3")
        #expect(try settledExtension(taggedADTS, suggestedFilename: "x.mp3", mimeType: "audio/mpeg") == "aac")
    }

    @Test("Completed sibling probe matches only an unclaimed audio file of the recorded size and hash")
    func completedSiblingProbe() throws {
        let baseDirectory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: baseDirectory) }
        let fileStore = EpisodeDownloadFileStore(baseDirectory: baseDirectory)
        try fileStore.prepareDownloadsDirectory()
        let episodeID = "sibling"
        let audio = Data("ID3 sibling audio".utf8)
        let size = Int64(audio.count)
        let hash = OpenCastSHA256.hash(audio)
        func probe(sha256: String = "", excluding: Set<String> = []) -> String? {
            fileStore.completedSiblingRelativePath(
                episodeID: episodeID,
                expectedSize: size,
                expectedSHA256: sha256,
                excluding: excluding
            )
        }
        try audio.write(to: fileStore.temporaryFileURL(episodeID: episodeID, token: "token"))
        try audio.write(to: fileStore.pausedPartialFileURL(episodeID: episodeID))
        #expect(probe() == nil)

        let wrongSizePath = fileStore.relativePath(episodeID: episodeID, extension: "m4a")
        try Data("ID3 a longer sibling".utf8).write(to: fileStore.fileURL(relativePath: wrongSizePath))
        #expect(probe() == nil)

        // Same size, other bytes: only a record without a hash may adopt it.
        let staleSiblingPath = fileStore.relativePath(episodeID: episodeID, extension: "aac")
        try Data("ID3 stale sibling".utf8).write(to: fileStore.fileURL(relativePath: staleSiblingPath))
        #expect(probe() == staleSiblingPath)
        #expect(probe(sha256: hash) == nil)

        let siblingPath = fileStore.relativePath(episodeID: episodeID, extension: "mp3")
        try audio.write(to: fileStore.fileURL(relativePath: siblingPath))
        #expect(probe(sha256: hash) == siblingPath)
        #expect(probe(sha256: hash, excluding: [siblingPath]) == nil)
    }

    @Test("Download validation rejects empty files, web pages and declared text, unless the bytes are audio")
    func downloadValidation() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appending(path: "validate.partial")
        func isAccepted(_ data: Data, _ mimeType: String?) throws -> Bool {
            try data.write(to: fileURL)
            do {
                try EpisodeDownloadAudioFormat.validate(fileAt: fileURL, mimeType: mimeType)
                return true
            } catch EpisodeDownloadError.notAudio {
                return false
            }
        }
        let audio = EpisodeDownloadAudioFixtures.taggedMP3
        let webPage = Data("\u{FEFF}\n<!DOCTYPE html>\n<html><body>Sign in</body></html>".utf8)
        let unrecognized = Data([0x12, 0x34, 0x56, 0x78])

        #expect(try !isAccepted(Data(), "audio/mpeg"))
        #expect(try !isAccepted(Data(), nil))
        #expect(try !isAccepted(webPage, "text/html"))
        #expect(try !isAccepted(webPage, nil))
        #expect(try !isAccepted(webPage, "audio/mpeg"))
        #expect(try !isAccepted(Data("Not found".utf8), "text/plain"))
        #expect(try !isAccepted(Data("{\"error\":true}".utf8), "application/json"))
        #expect(try !isAccepted(Data("{\"error\":true}".utf8), "application/problem+json"))

        #expect(try isAccepted(audio, "text/plain"))
        #expect(try isAccepted(audio, "text/html; charset=utf-8"))
        #expect(try isAccepted(audio, nil))
        #expect(try isAccepted(unrecognized, "application/octet-stream"))
        #expect(try isAccepted(unrecognized, "audio/mpeg"))
        #expect(try isAccepted(unrecognized, nil))
    }

    @Test("Both downloaders keep a transfer off expensive and constrained networks only when told to", arguments: [true, false])
    func downloadersApplyUnmeteredRequirement(requiresUnmeteredNetwork: Bool) async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let background = makeBackgroundDownloader()
        defer { background.session.invalidateAndCancel() }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [EpisodeDownloadTestURLProtocol.self]
        let downloaders: [any EpisodeAudioDownloading] = [
            URLSessionEpisodeAudioDownloader(configuration: configuration),
            background,
        ]

        for downloader in downloaders {
            EpisodeDownloadTestURLProtocol.configure(stubs: [
                (statusCode: 200, headers: [:], body: EpisodeDownloadAudioFixtures.taggedMP3),
            ])
            try await downloader.download(
                from: try #require(URL(string: "https://example.com/network.mp3")),
                to: directory.appending(path: "network-\(UUID().uuidString).partial"),
                resume: nil,
                requiresUnmeteredNetwork: requiresUnmeteredNetwork,
                onResponseMetadata: { _ in },
                progress: { _, _ in }
            )

            let request = try #require(EpisodeDownloadTestURLProtocol.requests.first)
            #expect(request.allowsExpensiveNetworkAccess == !requiresUnmeteredNetwork)
            #expect(request.allowsConstrainedNetworkAccess == !requiresUnmeteredNetwork)
        }
    }

    @Test("A detached download that gets a bad status or a web page reports its failure once and leaves no file")
    func detachedFailureIsReported() async throws {
        let fileStore = EpisodeDownloadFileStore(baseDirectory: try makeTemporaryDirectory())
        defer { try? FileManager.default.removeItem(at: fileStore.baseDirectory) }
        let webPage = Data("<html><body>Sign in</body></html>".utf8)
        let cases: [(stub: EpisodeDownloadTestURLProtocol.Stub, error: EpisodeDownloadError)] = [
            ((statusCode: 503, headers: [:], body: Data("busy".utf8)), .invalidHTTPStatus(503)),
            ((statusCode: 200, headers: ["Content-Type": "text/html"], body: webPage), .notAudio),
        ]

        for (stub, error) in cases {
            let downloader = makeBackgroundDownloader()
            defer { downloader.session.invalidateAndCancel() }
            let reports = HandlerCallCounter()
            downloader.setOrphanFinishedHandler { reports.count += 1 }
            EpisodeDownloadTestURLProtocol.configure(stubs: [stub])

            try startDetachedDownload(episodeID: "detached", fileStore: fileStore, on: downloader)

            #expect(await waitUntil { reports.count == 1 })
            #expect(downloader.takeDetachedFailure(stem: "other") == nil)
            #expect(downloader.takeDetachedFailure(stem: "detached")?.localizedDescription == error.localizedDescription)
            #expect(downloader.takeDetachedFailure(stem: "detached") == nil)
            #expect(try fileStore.finishedBackgroundDownloadURL(episodeID: "detached") == nil)
        }
    }

    @Test("A detached download of audio labeled as text still leaves its finished file")
    func detachedAudioLabeledTextFinishes() async throws {
        let fileStore = EpisodeDownloadFileStore(baseDirectory: try makeTemporaryDirectory())
        defer { try? FileManager.default.removeItem(at: fileStore.baseDirectory) }
        let downloader = makeBackgroundDownloader()
        defer { downloader.session.invalidateAndCancel() }
        let reports = HandlerCallCounter()
        downloader.setOrphanFinishedHandler { reports.count += 1 }
        let audio = EpisodeDownloadAudioFixtures.taggedMP3
        EpisodeDownloadTestURLProtocol.configure(stubs: [
            (statusCode: 200, headers: ["Content-Type": "text/plain"], body: audio),
        ])

        try startDetachedDownload(episodeID: "detached", fileStore: fileStore, on: downloader)

        #expect(await waitUntil { reports.count == 1 })
        let finishedURL = try #require(try fileStore.finishedBackgroundDownloadURL(episodeID: "detached"))
        #expect(try Data(contentsOf: finishedURL) == audio)
        #expect(downloader.takeDetachedFailure(stem: "detached") == nil)
    }

    @Test("Cancelling detached downloads stops the named ones without reporting a failure")
    func cancellingDetachedDownloads() async throws {
        let fileStore = EpisodeDownloadFileStore(baseDirectory: try makeTemporaryDirectory())
        defer { try? FileManager.default.removeItem(at: fileStore.baseDirectory) }
        let downloader = makeBackgroundDownloader()
        defer { downloader.session.invalidateAndCancel() }
        let reports = HandlerCallCounter()
        downloader.setOrphanFinishedHandler { reports.count += 1 }
        let hangingStub: EpisodeDownloadTestURLProtocol.Stub = (
            statusCode: 200,
            headers: ["Content-Length": "100"],
            body: Data("partial".utf8)
        )
        EpisodeDownloadTestURLProtocol.configure(stubs: [hangingStub, hangingStub], finishesResponses: false)
        let cancelled = try startDetachedDownload(episodeID: "cancelled", fileStore: fileStore, on: downloader)
        let kept = try startDetachedDownload(episodeID: "kept", fileStore: fileStore, on: downloader)
        #expect(await downloader.liveDetachedTemporaryPaths().count == 2)

        downloader.cancelDetachedDownloads(stems: ["cancelled"])

        #expect(await waitUntil { cancelled.state == .completed })
        try await Task.sleep(for: .milliseconds(100))
        #expect(kept.state == .running)
        #expect(reports.count == 0)
        #expect(downloader.takeDetachedFailure(stem: "cancelled") == nil)

        // A cancel the app didn't make, as a force quit does, is a failure.
        kept.cancel()
        #expect(await waitUntil { reports.count == 1 })
        #expect(downloader.takeDetachedFailure(stem: "kept")?.localizedDescription
            == EpisodeDownloadError.interrupted.localizedDescription)
    }

    @Test("A detached download that finishes after its cancel leaves no file, and a new download is unaffected")
    func lateFinishAfterCancelIsDropped() async throws {
        let fileStore = EpisodeDownloadFileStore(baseDirectory: try makeTemporaryDirectory())
        defer { try? FileManager.default.removeItem(at: fileStore.baseDirectory) }
        let downloader = makeBackgroundDownloader()
        defer { downloader.session.invalidateAndCancel() }
        let reports = HandlerCallCounter()
        downloader.setOrphanFinishedHandler { reports.count += 1 }
        let audio = EpisodeDownloadAudioFixtures.taggedMP3
        EpisodeDownloadTestURLProtocol.configure(stubs: [
            (statusCode: 200, headers: [:], body: audio),
            (statusCode: 200, headers: [:], body: audio),
        ])
        downloader.cancelDetachedDownloads(stems: ["late"])
        // The cancel has listed the session's tasks once this returns, so it can't stop the next one.
        _ = await downloader.liveDetachedTemporaryPaths()

        let late = try startDetachedDownload(episodeID: "late", fileStore: fileStore, on: downloader)
        #expect(await waitUntil { late.state == .completed })
        try await Task.sleep(for: .milliseconds(100))
        #expect(try fileStore.finishedBackgroundDownloadURL(episodeID: "late") == nil)
        #expect(reports.count == 0)

        let temporaryURL = fileStore.temporaryFileURL(episodeID: "late", token: UUID().uuidString)
        try await downloader.download(
            from: try #require(URL(string: "https://example.com/late.mp3")),
            to: temporaryURL,
            resume: nil,
            onResponseMetadata: { _ in },
            progress: { _, _ in }
        )
        #expect(try Data(contentsOf: temporaryURL) == audio)
    }

    @Test("A cancel before, at or after the start of a background download ends it as cancelled", arguments: BackgroundDownloadCancelMoment.allCases)
    func cancellingBackgroundDownloadAlwaysEndsIt(moment: BackgroundDownloadCancelMoment) async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let downloader = makeBackgroundDownloader()
        defer { downloader.session.invalidateAndCancel() }
        let sourceURL = try #require(URL(string: "https://example.com/cancelled.mp3"))
        let temporaryURL = directory.appending(path: "cancelled-token.partial")
        EpisodeDownloadTestURLProtocol.configure(
            stubs: [(statusCode: 200, headers: ["Content-Length": "100"], body: Data("partial".utf8))],
            finishesResponses: false
        )
        if moment != .afterStart {
            downloader.beforeWaiterStoredForTesting = { task in
                if moment == .beforeWaiter {
                    cancelCurrentTask()
                }
                // Holds the waiter back until the session has reported the cancelled task.
                let deadline = Date.now.addingTimeInterval(5)
                while task.state != .completed, Date.now < deadline {
                    Thread.sleep(forTimeInterval: 0.01)
                }
                Thread.sleep(forTimeInterval: 0.1)
            }
        }

        var outcome: Result<Void, any Error>?
        let download = Task {
            if moment == .beforeCall {
                cancelCurrentTask()
            }
            do {
                try await downloader.download(
                    from: sourceURL,
                    to: temporaryURL,
                    resume: nil,
                    onResponseMetadata: { _ in },
                    progress: { _, _ in }
                )
                outcome = .success(())
            } catch {
                outcome = .failure(error)
            }
        }
        if moment == .afterStart {
            #expect(await waitUntil { EpisodeDownloadTestURLProtocol.requests.count == 1 })
            download.cancel()
        }

        // Not `download.value`: a lost result would hang the test instead of failing it.
        try #require(await waitUntil(timeout: .seconds(10)) { outcome != nil })
        #expect(throws: CancellationError.self) { try outcome?.get() }
    }

    @Test("The system's completion handler waits until the delivered downloads are saved, and runs once")
    func eventsHandlerWaitsForSettling() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let downloader = makeBackgroundDownloader()
        defer { downloader.session.invalidateAndCancel() }
        let temporaryURL = directory.appending(path: "delivered-token.partial")
        EpisodeDownloadTestURLProtocol.configure(stubs: [
            (statusCode: 200, headers: [:], body: EpisodeDownloadAudioFixtures.taggedMP3),
        ])
        try await downloader.download(
            from: try #require(URL(string: "https://example.com/delivered.mp3")),
            to: temporaryURL,
            resume: nil,
            onResponseMetadata: { _ in },
            progress: { _, _ in }
        )
        let calls = HandlerCallCounter()
        let (saved, save) = AsyncStream<Void>.makeStream()
        var settledPaths: Set<String>?
        downloader.handleEvents(
            timeLimit: .seconds(60),
            settle: { temporaryPaths in
                settledPaths = temporaryPaths
                for await _ in saved {}
            },
            completionHandler: { calls.count += 1 }
        )

        downloader.urlSessionDidFinishEvents(forBackgroundURLSession: downloader.session)

        #expect(await waitUntil(timeout: .seconds(10)) { settledPaths != nil })
        try await Task.sleep(for: .milliseconds(100))
        #expect(settledPaths == [temporaryURL.path])
        #expect(calls.count == 0)

        save.finish()
        #expect(await waitUntil(timeout: .seconds(10)) { calls.count == 1 })
        downloader.urlSessionDidFinishEvents(forBackgroundURLSession: downloader.session)
        try await Task.sleep(for: .milliseconds(100))
        #expect(calls.count == 1)
    }

    @Test("At its time limit the system's completion handler runs once, though the save or the last event never came", arguments: [true, false])
    func eventsHandlerRunsAtTimeLimit(eventsFinish: Bool) async throws {
        let downloader = makeBackgroundDownloader()
        defer { downloader.session.invalidateAndCancel() }
        let calls = HandlerCallCounter()
        let (saved, save) = AsyncStream<Void>.makeStream()
        downloader.handleEvents(
            timeLimit: .milliseconds(100),
            settle: { _ in
                for await _ in saved {}
            },
            completionHandler: { calls.count += 1 }
        )
        if eventsFinish {
            downloader.urlSessionDidFinishEvents(forBackgroundURLSession: downloader.session)
        }

        #expect(await waitUntil(timeout: .seconds(10)) { calls.count == 1 })

        save.finish()
        downloader.urlSessionDidFinishEvents(forBackgroundURLSession: downloader.session)
        try await Task.sleep(for: .milliseconds(100))
        #expect(calls.count == 1)
    }

    @Test("Resume response policy handles partial, full, and unsatisfiable responses")
    func resumeResponsePolicyHandlesExpectedResponses() {
        #expect(
            EpisodeDownloadResumeResponsePolicy.evaluate(
                statusCode: 206,
                resumeOffset: 128,
                headers: ["content-range": "bytes 128-511/1024"]
            ) == .append(bytesExpected: 1024)
        )
        #expect(
            EpisodeDownloadResumeResponsePolicy.evaluate(
                statusCode: 200,
                resumeOffset: 128,
                headers: ["Content-Length": "1024"]
            ) == .restart(bytesExpected: 1024, requiresNewRequest: false)
        )
        #expect(
            EpisodeDownloadResumeResponsePolicy.evaluate(
                statusCode: 416,
                resumeOffset: 128,
                headers: [:]
            ) == .restart(bytesExpected: nil, requiresNewRequest: true)
        )
    }

    @Test("Resume response policy rejects unsafe append responses")
    func resumeResponsePolicyRejectsUnsafeAppendResponses() {
        #expect(
            EpisodeDownloadResumeResponsePolicy.evaluate(
                statusCode: 206,
                resumeOffset: 128,
                headers: ["Content-Range": "bytes 64-511/1024"]
            ) == .restart(bytesExpected: nil, requiresNewRequest: true)
        )
        #expect(
            EpisodeDownloadResumeResponsePolicy.evaluate(
                statusCode: 206,
                resumeOffset: 128,
                headers: [:]
            ) == .restart(bytesExpected: nil, requiresNewRequest: true)
        )
        #expect(
            EpisodeDownloadResumeResponsePolicy.evaluate(
                statusCode: 206,
                resumeOffset: 128,
                headers: ["Content-Range": "bytes 128-511/not-a-number"]
            ) == .restart(bytesExpected: nil, requiresNewRequest: true)
        )
        #expect(
            EpisodeDownloadResumeResponsePolicy.evaluate(
                statusCode: 206,
                resumeOffset: 128,
                headers: ["Content-Range": "bytes 128-511/*"]
            ) == .restart(bytesExpected: nil, requiresNewRequest: true)
        )
        #expect(
            EpisodeDownloadResumeResponsePolicy.evaluate(
                statusCode: 416,
                resumeOffset: 0,
                headers: [:]
            ) == .fail(statusCode: 416)
        )
        #expect(
            EpisodeDownloadResumeResponsePolicy.evaluate(
                statusCode: 503,
                resumeOffset: 128,
                headers: [:]
            ) == .fail(statusCode: 503)
        )
    }

    @Test("Paused partial has stable name and moves back to a token temporary file")
    func pausedPartialRoundTrip() throws {
        let baseDirectory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: baseDirectory) }
        let fileStore = EpisodeDownloadFileStore(baseDirectory: baseDirectory)
        let episodeID = "episode with spaces"
        let temporaryURL = fileStore.temporaryFileURL(episodeID: episodeID, token: "first")
        let partialData = Data("partial audio".utf8)
        try fileStore.prepareDownloadsDirectory()
        try partialData.write(to: temporaryURL)

        let size = try fileStore.promoteTemporaryFileToPausedPartial(
            temporaryURL,
            episodeID: episodeID
        )
        let pausedURL = fileStore.pausedPartialFileURL(episodeID: episodeID)
        let sourceURL = try #require(URL(string: "https://example.com/audio.partial"))
        let finalRelativePath = fileStore.relativePath(
            episodeID: episodeID,
            sourceAudioURL: sourceURL
        )

        #expect(pausedURL.lastPathComponent == "episode-with-spaces.partial")
        #expect(fileStore.fileURL(relativePath: finalRelativePath) != pausedURL)
        #expect(size == Int64(partialData.count))
        #expect(FileManager.default.fileExists(atPath: temporaryURL.path) == false)
        #expect(try Data(contentsOf: pausedURL) == partialData)

        let resumedURL = try fileStore.movePausedPartialToTemporaryFile(
            episodeID: episodeID,
            token: "second"
        )
        #expect(resumedURL == fileStore.temporaryFileURL(episodeID: episodeID, token: "second"))
        #expect(FileManager.default.fileExists(atPath: pausedURL.path) == false)
        #expect(try Data(contentsOf: resumedURL) == partialData)
    }

    @Test("Adopting a temporary partial keeps the newest file and removes older tokens")
    func adoptingNewestTemporaryPartial() throws {
        let baseDirectory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: baseDirectory) }
        let fileStore = EpisodeDownloadFileStore(baseDirectory: baseDirectory)
        let episodeID = "adopt-partial"
        let olderURL = fileStore.temporaryFileURL(episodeID: episodeID, token: "older")
        let newerURL = fileStore.temporaryFileURL(episodeID: episodeID, token: "newer")
        let olderData = Data("old".utf8)
        let newerData = Data("newer partial".utf8)
        try fileStore.prepareDownloadsDirectory()
        try olderData.write(to: olderURL)
        try newerData.write(to: newerURL)
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSince1970: 1)],
            ofItemAtPath: olderURL.path
        )
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSince1970: 2)],
            ofItemAtPath: newerURL.path
        )

        let adoptedSize = try fileStore.adoptNewestTemporaryPartial(episodeID: episodeID)
        let pausedURL = fileStore.pausedPartialFileURL(episodeID: episodeID)

        #expect(adoptedSize == Int64(newerData.count))
        #expect(try Data(contentsOf: pausedURL) == newerData)
        #expect(FileManager.default.fileExists(atPath: olderURL.path) == false)
        #expect(FileManager.default.fileExists(atPath: newerURL.path) == false)
    }

    @Test("Removing a paused partial leaves token temporary files untouched")
    func removingPausedPartialLeavesTemporaryFiles() throws {
        let baseDirectory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: baseDirectory) }
        let fileStore = EpisodeDownloadFileStore(baseDirectory: baseDirectory)
        let episodeID = "remove-paused"
        let temporaryURL = fileStore.temporaryFileURL(episodeID: episodeID, token: "active")
        let pausedURL = fileStore.pausedPartialFileURL(episodeID: episodeID)
        try fileStore.prepareDownloadsDirectory()
        try Data("temporary".utf8).write(to: temporaryURL)
        try Data("paused".utf8).write(to: pausedURL)

        try fileStore.removePausedPartial(episodeID: episodeID)

        #expect(FileManager.default.fileExists(atPath: pausedURL.path) == false)
        #expect(FileManager.default.fileExists(atPath: temporaryURL.path))
    }

    @Test("Adopting from a missing downloads directory returns nil")
    func adoptingFromMissingDirectoryReturnsNil() throws {
        let baseDirectory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: baseDirectory) }
        let fileStore = EpisodeDownloadFileStore(baseDirectory: baseDirectory)

        #expect(try fileStore.adoptNewestTemporaryPartial(episodeID: "missing") == nil)
    }

    private func makeBackgroundDownloader() -> BackgroundEpisodeAudioDownloader {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [EpisodeDownloadTestURLProtocol.self]
        return BackgroundEpisodeAudioDownloader(
            foreground: URLSessionEpisodeAudioDownloader(configuration: configuration),
            configuration: configuration
        )
    }

    /// Starts a task straight on the session, as one from an earlier process appears: described
    /// by its temporary path, with no caller waiting.
    @discardableResult
    private func startDetachedDownload(
        episodeID: String,
        fileStore: EpisodeDownloadFileStore,
        on downloader: BackgroundEpisodeAudioDownloader
    ) throws -> URLSessionDownloadTask {
        let url = try #require(URL(string: "https://example.com/\(episodeID).mp3"))
        let task = try #require(downloader.session).downloadTask(with: url)
        task.taskDescription = fileStore.temporaryFileURL(episodeID: episodeID, token: UUID().uuidString).path
        task.resume()
        return task
    }

    private func deliveredMetadata(
        for response: HTTPURLResponse,
        resumeOffset: Int64 = 0,
        in directory: URL
    ) async throws -> EpisodeDownloadResponseMetadata? {
        let temporaryURL = directory.appending(path: "\(UUID().uuidString).partial")
        try Data(repeating: 0x61, count: Int(resumeOffset)).write(to: temporaryURL)
        let (_, progressContinuation) = AsyncStream<URLSessionEpisodeAudioDownloadDelegate.ProgressUpdate>.makeStream()
        let delivered = OSAllocatedUnfairLock<EpisodeDownloadResponseMetadata?>(initialState: nil)
        let delegate = URLSessionEpisodeAudioDownloadDelegate(
            temporaryURL: temporaryURL,
            resumeOffset: resumeOffset,
            resume: resumeOffset > 0
                ? EpisodeDownloadResumeContext(offset: resumeOffset, entityTag: "\"version-1\"", lastModified: nil)
                : nil,
            progressInterval: .milliseconds(250),
            progressContinuation: progressContinuation,
            onResponseMetadata: { metadata in
                delivered.withLock { $0 = metadata }
            }
        )
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let dataTask = session.dataTask(with: try #require(response.url))

        let disposition = await withCheckedContinuation { continuation in
            delegate.urlSession(session, dataTask: dataTask, didReceive: response) { disposition in
                continuation.resume(returning: disposition)
            }
        }
        #expect(disposition == .allow)
        return delivered.withLock { $0 }
    }

    private func makeTemporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(
            path: "OpenCastDownloadInfrastructureTests-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}

/// Synchronous, so it needs no `await` where `withUnsafeCurrentTask` has an async overload.
nonisolated private func cancelCurrentTask() {
    withUnsafeCurrentTask { $0?.cancel() }
}

enum BackgroundDownloadCancelMoment: CaseIterable, Sendable {
    case beforeCall
    case beforeWaiter
    case afterStart
}

@MainActor
private final class HandlerCallCounter {
    var count = 0
}
