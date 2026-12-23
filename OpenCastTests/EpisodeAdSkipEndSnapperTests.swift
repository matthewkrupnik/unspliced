import AVFoundation
import Foundation
import OpenCastTranscription
import Testing
@testable import OpenCast

@MainActor
struct EpisodeAdSkipEndSnapperTests {
    /// One level per 20 ms from 9.1 s: speech at -15 dB with pauses at -50 dB.
    private func levels(pauses: [ClosedRange<TimeInterval>]) -> [Float] {
        (0..<60).map { index in
            let middle = 9.1 + (Double(index) + 0.5) * EpisodeAdSkipEndSnapper.frameLength
            return pauses.contains { $0.contains(middle) } ? -50 : -15
        }
    }

    private func end(pauses: [ClosedRange<TimeInterval>], lastWordStart: TimeInterval? = 9.2) -> TimeInterval {
        EpisodeAdSkipEndSnapper.snappedEnd(
            10, levels: levels(pauses: pauses), windowStart: 9.1, lastWordStart: lastWordStart
        )
    }

    @Test func lateEndMovesBackIntoThePauseBeforeTheShowResumes() {
        #expect(abs(end(pauses: [9.3...9.6]) - 9.55) < 0.001)
        #expect(abs(end(pauses: [9.3...9.6], lastWordStart: nil) - 9.55) < 0.001)
    }

    @Test func endStaysWithoutAClearPause() {
        #expect(end(pauses: []) == 10)
        #expect(end(pauses: [9.4...9.46]) == 10)
    }

    @Test func endAlreadyAtAPauseStays() {
        #expect(end(pauses: [9.3...9.5, 9.9...10.2]) == 10)
        #expect(end(pauses: [9.3...9.5, 10.06...10.24]) == 10)
    }

    @Test func pauseBeforeTheLastAdWordIsNotUsed() {
        #expect(end(pauses: [9.3...9.6], lastWordStart: 9.6) == 10)
    }

    @Test func readsThePauseFromTheAudioFile() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        try writeTone(to: url, silence: 2.3..<2.6)
        let input = document(endTime: 3)
        let result = await EpisodeAdSkipEndSnapper.snapped(input, transcript: transcript(), audioURL: url)
        #expect(abs(result.spans[0].endTime - 2.55) < 0.021)
        #expect(result.spans[0].startTime == 1)

        let missing = await EpisodeAdSkipEndSnapper.snapped(
            input, transcript: transcript(), audioURL: url.appendingPathExtension("missing")
        )
        #expect(missing == input)
    }

    private func writeTone(to url: URL, silence: Range<TimeInterval>) throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 80_000))
        buffer.frameLength = 80_000
        let samples = try #require(buffer.floatChannelData)[0]
        for frame in 0..<80_000 {
            let time = Double(frame) / 16_000
            samples[frame] = silence.contains(time) ? 0 : Float(0.3 * sin(2 * .pi * 220 * time))
        }
        try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer)
    }

    private func transcript() -> EpisodeTranscriptDocument {
        let segment = OpenCastTranscriptSegment(
            id: 0, start: 1, end: 3, text: "Sponsor offer.", avgLogProbability: 0, noSpeechProbability: 0,
            words: [.init(start: 1, end: 2, text: "Sponsor"), .init(start: 2, end: 3, text: "offer.")]
        )
        return .init(
            schemaVersion: 3, episodeID: "episode", podcastID: "show", sourceAudioURL: "https://example.com/audio.mp3",
            sourceFileByteCount: 100, sourceFileSHA256: "audio-hash", modelIdentifier: "test", modelVersion: "1",
            modelTreeSHA256: "", languageCode: "en", audioDuration: 5, checkpoints: [], segments: [segment],
            text: segment.text, timings: EpisodeTranscriptTimings(), createdAt: .now, updatedAt: .now
        )
    }

    private func document(endTime: TimeInterval) -> EpisodeAdAnalysisDocument {
        .init(
            schemaVersion: 1, episodeID: "episode", podcastID: "show", requestID: "request",
            transcriptFingerprint: "fingerprint", transcriptUpdatedAt: .now, transcriptSegmentCount: 1,
            model: "test", policy: "promo_ad_breaks_v3",
            spans: [.init(id: 0, kind: .insertedAd, label: "Sponsor", startSegmentID: 0, endSegmentID: 0,
                          startTime: 1, endTime: endTime, confidence: 1, evidenceQuote: "Sponsor offer")],
            warnings: [], usage: nil, createdAt: .now, updatedAt: .now
        )
    }
}
