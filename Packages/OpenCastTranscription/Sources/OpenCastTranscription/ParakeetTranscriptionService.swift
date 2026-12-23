import FluidAudio
import Foundation

/// Runs the downloaded Parakeet TDT v2 model (English) through FluidAudio.
///
/// The episode is decoded in slices of about five minutes, read from the same
/// on-disk PCM spill the Whisper path uses, so memory does not grow with
/// episode length. Each slice ends at the quietest point near its target end,
/// so a cut rarely splits a word, and each finished slice is a checkpoint: an
/// interrupted run resumes from the last one, like Whisper's windows.
public actor ParakeetTranscriptionService {
    static let sliceSeconds: TimeInterval = 300
    /// How far back from a slice's target end to look for a quiet cut.
    static let cutSearchSeconds: TimeInterval = 3
    static let sampleRate = 16_000

    private let modelLocator: any OpenCastWhisperModelLocating
    private let audioLoader: any OpenCastTranscriptionAudioLoading
    private var manager: (modelFolder: URL, manager: AsrManager)?

    public init(modelLocator: any OpenCastWhisperModelLocating) {
        self.init(modelLocator: modelLocator, audioLoader: AudioProcessorTranscriptionAudioLoader())
    }

    init(modelLocator: any OpenCastWhisperModelLocating, audioLoader: any OpenCastTranscriptionAudioLoading) {
        self.modelLocator = modelLocator
        self.audioLoader = audioLoader
    }

    public nonisolated func transcribe(
        _ request: OpenCastLongFormTranscriptionRequest
    ) -> AsyncThrowingStream<OpenCastLongFormTranscriptionEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await performTranscribe(request, continuation: continuation)
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { @Sendable _ in
                task.cancel()
            }
        }
    }

    public func unload() async {
        await manager?.manager.cleanup()
        manager = nil
    }

    private func performTranscribe(
        _ request: OpenCastLongFormTranscriptionRequest,
        continuation: AsyncThrowingStream<OpenCastLongFormTranscriptionEvent, Error>.Continuation
    ) async throws {
        try Task.checkCancellation()
        guard FileManager.default.fileExists(atPath: request.audioFileURL.path) else {
            throw OpenCastTranscriptionError.audioFileNotFound(request.audioFileURL)
        }
        let resumeStart = request.resumeStart ?? 0
        guard resumeStart.isFinite, resumeStart >= 0 else {
            throw OpenCastTranscriptionError.invalidResumeStart(resumeStart)
        }

        let clock = ContinuousClock()
        let pipelineStart = clock.now

        let audioLoadStart = clock.now
        let spillURL = OpenCastTranscriptionService.makeAudioSpillFileURL()
        defer { try? FileManager.default.removeItem(at: spillURL) }
        let sampleCount = try await audioLoader.spillSamples(
            from: request.audioFileURL,
            clipStart: 0,
            clipDuration: nil,
            to: spillURL
        )
        let audioLoading = audioLoadStart.duration(to: clock.now).timeInterval
        try Task.checkCancellation()
        guard sampleCount > 0 else {
            throw OpenCastTranscriptionError.emptyAudioClip(clipStart: 0, clipDuration: 0)
        }
        let reader = try PCMSpillReader(fileURL: spillURL, sampleCount: sampleCount)

        let audioDuration = Double(sampleCount) / Double(Self.sampleRate)
        guard resumeStart < audioDuration else {
            throw OpenCastTranscriptionError.invalidResumeStart(resumeStart)
        }
        let endSample = min(sampleCount, request.clipEnd.map { Int($0 * Double(Self.sampleRate)) } ?? sampleCount)
        let startSample = Int(resumeStart * Double(Self.sampleRate))
        guard endSample > startSample else {
            throw OpenCastTranscriptionError.invalidClipDuration((request.clipEnd ?? audioDuration) - resumeStart)
        }

        let location = try modelLocator.modelLocation()
        let modelLoadStart = clock.now
        let asrManager = try await loadedManager(modelFolder: location.modelFolder)
        let modelLoading = modelLoadStart.duration(to: clock.now).timeInterval

        continuation.yield(.progress(OpenCastLongFormTranscriptionProgress(
            audioDuration: audioDuration,
            completedDuration: resumeStart,
            checkpointCount: 0
        )))

        let transcriptionStart = clock.now
        var segments: [OpenCastTranscriptSegment] = []
        var sliceStart = startSample
        var sliceIndex = 0
        while sliceStart < endSample {
            try Task.checkCancellation()
            let sliceEnd = try Self.sliceEnd(start: sliceStart, limit: endSample, reader: reader)
            let samples = try reader.samples(in: sliceStart..<sliceEnd)
            let offset = Double(sliceStart) / Double(Self.sampleRate)
            var decoderState = TdtDecoderState.make(decoderLayers: await asrManager.decoderLayerCount)
            let result = try await asrManager.transcribe(samples, decoderState: &decoderState)
            try Task.checkCancellation()

            segments += Self.segments(from: result, offset: offset, firstID: segments.count)
            sliceStart = sliceEnd
            sliceIndex += 1
            let completed = Double(sliceEnd) / Double(Self.sampleRate)
            continuation.yield(.checkpoint(OpenCastLongFormTranscriptionCheckpoint(
                index: sliceIndex,
                audioDuration: audioDuration,
                completedDuration: completed,
                segments: segments,
                text: Self.text(of: segments)
            )))
            continuation.yield(.progress(OpenCastLongFormTranscriptionProgress(
                audioDuration: audioDuration,
                completedDuration: completed,
                checkpointCount: sliceIndex,
                currentWindowIndex: sliceIndex
            )))
        }
        let transcription = transcriptionStart.duration(to: clock.now).timeInterval
        try Self.validateResult(segments, resumeStart: resumeStart)

        let processedAudioDuration = Double(endSample - startSample) / Double(Self.sampleRate)
        continuation.yield(.finished(OpenCastTranscriptionResult(
            modelIdentifier: location.modelIdentifier,
            languageCode: request.languageCode,
            text: Self.text(of: segments),
            segments: segments,
            timings: OpenCastTranscriptionTimings(
                audioDuration: audioDuration,
                processedAudioDuration: processedAudioDuration,
                modelLoading: modelLoading,
                audioLoading: audioLoading,
                transcription: transcription,
                fullPipeline: pipelineStart.duration(to: clock.now).timeInterval,
                realTimeFactor: transcription / processedAudioDuration,
                decodingWindowCount: sliceIndex
            )
        )))
    }

    private func loadedManager(modelFolder: URL) async throws -> AsrManager {
        if let manager, manager.modelFolder == modelFolder {
            return manager.manager
        }
        await unload()
        // FluidAudio's default configuration keeps every component off the
        // GPU (CPU and Neural Engine), so runs are allowed in the background.
        let models = try AsrModels.loadLocal(from: modelFolder, version: .v2)
        let asrManager = AsrManager(config: .default, models: models)
        manager = (modelFolder, asrManager)
        return asrManager
    }

    /// A resumed run may have only music or silence left: the caller holds the
    /// earlier segments, so an empty remainder still finishes the transcript.
    static func validateResult(_ segments: [OpenCastTranscriptSegment], resumeStart: TimeInterval) throws {
        guard !segments.isEmpty || resumeStart > 0 else {
            throw OpenCastTranscriptionError.noTranscriptionResult
        }
    }

    /// The end of the slice starting at `start`: the target length, moved back
    /// to the quietest 50 ms frame in the last few seconds, or `limit`.
    static func sliceEnd(start: Int, limit: Int, reader: PCMSpillReader) throws -> Int {
        let target = start + Int(sliceSeconds * Double(sampleRate))
        // A short remainder joins this slice rather than becoming its own.
        guard target + Int(cutSearchSeconds * Double(sampleRate)) < limit else {
            return limit
        }
        let searchStart = target - Int(cutSearchSeconds * Double(sampleRate))
        let window = try reader.samples(in: searchStart..<target)
        return searchStart + quietestFrameStart(in: window, frameLength: sampleRate / 20)
    }

    static func quietestFrameStart(in samples: [Float], frameLength: Int) -> Int {
        var best = (start: max(0, samples.count - frameLength), energy: Float.greatestFiniteMagnitude)
        var start = 0
        while start + frameLength <= samples.count {
            var energy: Float = 0
            for sample in samples[start..<(start + frameLength)] {
                energy += sample * sample
            }
            if energy < best.energy {
                best = (start, energy)
            }
            start += frameLength
        }
        return best.start
    }

    /// Splits a slice's words into sentence-sized segments: a segment ends
    /// after `.`, `?` or `!`, at a pause of over a second, or at 40 words.
    static func segments(from result: ASRResult, offset: TimeInterval, firstID: Int) -> [OpenCastTranscriptSegment] {
        let words = buildWordTimings(from: result.tokenTimings ?? []).map {
            OpenCastTranscriptWord(start: offset + $0.startTime, end: offset + $0.endTime, text: $0.word)
        }
        let logConfidence = Double(log(max(result.confidence, .leastNonzeroMagnitude)))
        var segments: [OpenCastTranscriptSegment] = []
        var current: [OpenCastTranscriptWord] = []

        func flush() {
            guard let first = current.first, let last = current.last else {
                return
            }
            segments.append(OpenCastTranscriptSegment(
                id: firstID + segments.count,
                start: first.start,
                end: last.end,
                text: current.map(\.text).joined(separator: " "),
                avgLogProbability: logConfidence,
                noSpeechProbability: 0,
                words: current
            ))
            current = []
        }

        for word in words {
            if let previous = current.last, word.start - previous.end > 1 {
                flush()
            }
            current.append(word)
            if word.text.last.map({ ".?!".contains($0) }) == true || current.count >= 40 {
                flush()
            }
        }
        flush()
        return segments
    }

    static func text(of segments: [OpenCastTranscriptSegment]) -> String {
        segments.map(\.text).joined(separator: " ")
    }
}

/// Reads ranges of the 16 kHz mono Float32 spill file.
struct PCMSpillReader {
    private let handle: FileHandle
    let sampleCount: Int

    init(fileURL: URL, sampleCount: Int) throws {
        handle = try FileHandle(forReadingFrom: fileURL)
        self.sampleCount = sampleCount
    }

    func samples(in range: Range<Int>) throws -> [Float] {
        let stride = MemoryLayout<Float>.stride
        try handle.seek(toOffset: UInt64(range.lowerBound * stride))
        guard let data = try handle.read(upToCount: range.count * stride), data.count == range.count * stride else {
            throw OpenCastTranscriptionError.emptyAudioClip(
                clipStart: Double(range.lowerBound) / Double(ParakeetTranscriptionService.sampleRate),
                clipDuration: Double(range.count) / Double(ParakeetTranscriptionService.sampleRate)
            )
        }
        return data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }
}
