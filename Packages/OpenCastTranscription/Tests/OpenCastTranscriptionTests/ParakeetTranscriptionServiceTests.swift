import FluidAudio
import Foundation
@testable import OpenCastTranscription
import Testing

@Suite("Parakeet transcription")
struct ParakeetTranscriptionServiceTests {
    @Test("Words become sentence segments at absolute episode times")
    func wordsBecomeSentenceSegments() {
        let result = asrResult(tokens: [
            ("▁Hello", 0.0, 0.4), (",", 0.4, 0.5), ("▁world", 0.6, 1.0), (".", 1.0, 1.1),
            ("▁Next", 1.3, 1.6), ("▁one", 1.7, 2.0),
        ])

        let segments = ParakeetTranscriptionService.segments(from: result, offset: 300, firstID: 7)

        #expect(segments.map(\.text) == ["Hello, world.", "Next one"])
        #expect(segments.map(\.id) == [7, 8])
        #expect(segments[0].start == 300)
        #expect(abs(segments[0].end - 301.1) < 0.0001)
        #expect(segments[1].words?.map(\.text) == ["Next", "one"])
        #expect(segments[1].words?.first?.start == 301.3)
    }

    @Test("A pause of over a second starts a new segment")
    func longPauseSplitsSegments() {
        let result = asrResult(tokens: [("▁so", 0, 0.3), ("▁then", 1.5, 1.8)])

        let segments = ParakeetTranscriptionService.segments(from: result, offset: 0, firstID: 0)

        #expect(segments.map(\.text) == ["so", "then"])
    }

    @Test("Segment words reconstruct the segment text")
    func segmentWordsReconstructText() throws {
        let result = asrResult(tokens: [("▁It", 0, 0.2), ("'s", 0.2, 0.3), ("▁done", 0.4, 0.8), ("!", 0.8, 0.9)])

        let segment = try #require(ParakeetTranscriptionService.segments(from: result, offset: 0, firstID: 0).first)

        #expect(segment.text == "It's done!")
        #expect(segment.words?.map(\.text).joined(separator: " ") == segment.text)
    }

    @Test("The quietest frame is chosen as the cut")
    func quietestFrameIsChosen() {
        var samples = [Float](repeating: 0.5, count: 400)
        for index in 200..<300 {
            samples[index] = 0.01
        }

        #expect(ParakeetTranscriptionService.quietestFrameStart(in: samples, frameLength: 100) == 200)
    }

    @Test("Slices end near five minutes at a quiet point, and short tails join the last slice")
    func sliceEndsAtQuietPoint() throws {
        let rate = ParakeetTranscriptionService.sampleRate
        let count = 310 * rate
        var samples = [Float](repeating: 0.5, count: count)
        let quietStart = 299 * rate
        for index in quietStart..<(quietStart + rate / 20) {
            samples[index] = 0
        }
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pcm")
        defer { try? FileManager.default.removeItem(at: url) }
        try samples.withUnsafeBufferPointer { Data(buffer: $0) }.write(to: url)
        let reader = try PCMSpillReader(fileURL: url, sampleCount: count)

        #expect(try ParakeetTranscriptionService.sliceEnd(start: 0, limit: count, reader: reader) == quietStart)
        #expect(try ParakeetTranscriptionService.sliceEnd(start: 10 * rate, limit: count, reader: reader) == count)
    }

    @Test("A resumed run with only music or silence left finishes; a whole run without speech fails")
    func emptyResultFailsOnlyWithoutResume() throws {
        try ParakeetTranscriptionService.validateResult([], resumeStart: 300)

        #expect(throws: OpenCastTranscriptionError.noTranscriptionResult) {
            try ParakeetTranscriptionService.validateResult([], resumeStart: 0)
        }
    }

    @Test("Retired large-v3 downloads are deleted and current models kept")
    func retiredModelsAreDeleted() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let retired = root.appending(path: "openai_whisper-large-v3-v20240930_626MB/20240930_626MB-v1")
        let current = root.appending(path: OpenCastWhisperModel.parakeetV2.rawValue)
        try FileManager.default.createDirectory(at: retired, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: current, withIntermediateDirectories: true)

        try OpenCastWhisperModelInstallStore(rootDirectory: root, bundledRootDirectory: nil).deleteRetiredModels()

        #expect(!FileManager.default.fileExists(atPath: retired.deletingLastPathComponent().path))
        #expect(FileManager.default.fileExists(atPath: current.path))
    }

    private func asrResult(tokens: [(String, TimeInterval, TimeInterval)]) -> ASRResult {
        ASRResult(
            text: "",
            confidence: 0.9,
            duration: tokens.last?.2 ?? 0,
            processingTime: 0,
            tokenTimings: tokens.enumerated().map { index, token in
                TokenTiming(token: token.0, tokenId: index, startTime: token.1, endTime: token.2, confidence: 0.9)
            }
        )
    }
}
