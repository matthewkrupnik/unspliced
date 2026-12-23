import AVFoundation
import OpenCastTranscription

/// Ends each skip in the pause before the show resumes.
///
/// ASR stretches the last word before a short pause into the sound that follows it, so a skip
/// ending on that word's end lands inside the next sentence. The downloaded audio shows where
/// the pause really is. An end with no clear pause before it stays where it was.
nonisolated enum EpisodeAdSkipEndSnapper {
    static let searchBack: TimeInterval = 0.9
    static let searchAhead: TimeInterval = 0.3
    static let minimumPause: TimeInterval = 0.12
    /// How far below the surrounding speech a pause must fall.
    static let pauseDepth: Float = 20
    /// The skip lands this long before the sound resumes, so its first syllable is whole.
    static let landingLead: TimeInterval = 0.05
    static let frameLength: TimeInterval = 0.02

    @concurrent
    static func snapped(
        _ document: EpisodeAdAnalysisDocument,
        transcript: EpisodeTranscriptDocument,
        audioURL: URL
    ) async -> EpisodeAdAnalysisDocument {
        guard !document.spans.isEmpty, let file = try? AVAudioFile(forReading: audioURL) else { return document }
        var output = document
        for index in output.spans.indices {
            guard !Task.isCancelled else { return document }
            let span = output.spans[index]
            let windowStart = max(0, span.startTime, span.endTime - searchBack)
            guard windowStart < span.endTime,
                  let levels = levels(in: file, from: windowStart, to: span.endTime + searchAhead)
            else { continue }
            output.spans[index].endTime = snappedEnd(
                span.endTime,
                levels: levels,
                windowStart: windowStart,
                lastWordStart: lastWordStart(endingAt: span.endTime, in: transcript)
            )
        }
        return output
    }

    /// `levels` holds one dBFS value per `frameLength` from `windowStart`.
    static func snappedEnd(
        _ end: TimeInterval,
        levels: [Float],
        windowStart: TimeInterval,
        lastWordStart: TimeInterval?
    ) -> TimeInterval {
        guard !levels.isEmpty else { return end }
        let speechLevel = levels.sorted()[levels.count * 9 / 10]
        var pauses: [(start: TimeInterval, end: TimeInterval)] = []
        var index = 0
        while index < levels.count {
            let first = index
            while index < levels.count, levels[index] <= speechLevel - pauseDepth { index += 1 }
            let pause = (windowStart + Double(first) * frameLength, windowStart + Double(index) * frameLength)
            if pause.1 - pause.0 >= minimumPause - frameLength / 2 { pauses.append(pause) }
            index += 1
        }
        // A pause at or right after the end means the ASR end was right.
        guard !pauses.contains(where: { $0.end > end }),
              let pause = pauses.last,
              // An earlier pause sits before the ad's last word, not after it.
              pause.start > lastWordStart ?? windowStart
        else { return end }
        return max(pause.start, pause.end - landingLead)
    }

    private static func lastWordStart(endingAt end: TimeInterval, in transcript: EpisodeTranscriptDocument) -> TimeInterval? {
        transcript.segments.lazy
            .filter { $0.start < end && $0.end >= end - 0.01 }
            .flatMap { $0.words ?? [] }
            .first { abs($0.end - end) < 0.01 }?
            .start
    }

    private static func levels(in file: AVAudioFile, from start: TimeInterval, to end: TimeInterval) -> [Float]? {
        let rate = file.processingFormat.sampleRate
        let first = AVAudioFramePosition(start * rate)
        let count = min(AVAudioFramePosition(end * rate), file.length) - first
        guard count > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(count))
        else { return nil }
        file.framePosition = first
        guard (try? file.read(into: buffer, frameCount: AVAudioFrameCount(count))) != nil,
              let channels = buffer.floatChannelData
        else { return nil }
        let channelCount = Int(file.processingFormat.channelCount)
        let step = Int(rate * frameLength)
        return stride(from: 0, to: Int(buffer.frameLength) - step + 1, by: step).map { offset in
            var energy: Float = 0
            for channel in 0..<channelCount {
                for sample in offset..<(offset + step) {
                    energy += channels[channel][sample] * channels[channel][sample]
                }
            }
            return 10 * log10(max(energy / Float(step * channelCount), 1e-10))
        }
    }
}
