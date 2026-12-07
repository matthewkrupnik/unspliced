import Foundation

/// Third-party work shipped inside the app, with the license text its terms ask us to include.
/// Each text is a copy in `Resources/Acknowledgements/Acknowledgement-<id>.txt`.
struct Acknowledgement: Identifiable {
    let id: String
    let name: String
    let detail: String

    static let all = [
        Acknowledgement(id: "opencast", name: "opencast", detail: "Connor Larkin · MIT License. Unspliced is a fork of opencast."),
        Acknowledgement(id: "curl", name: "curl", detail: "Daniel Stenberg and contributors · curl License. Date parsing."),
        Acknowledgement(id: "ArgmaxOSS", name: "WhisperKit (Argmax OSS)", detail: "Argmax, Inc. · MIT License. On-device transcription."),
        Acknowledgement(id: "swift-transformers", name: "swift-transformers", detail: "Hugging Face SAS · Apache License 2.0. Tokenizers, via Argmax OSS."),
        Acknowledgement(id: "OpenAI-Whisper", name: "Whisper", detail: "OpenAI · MIT License. Speech recognition model."),
        Acknowledgement(id: "FluidAudio", name: "FluidAudio", detail: "FluidInference · Apache License 2.0. Runs the Accurate (Parakeet) model."),
        Acknowledgement(id: "fastcluster", name: "fastcluster", detail: "Daniel Müllner and Google Inc. · BSD License. Via FluidAudio."),
        Acknowledgement(id: "NVIDIA-Parakeet", name: "Parakeet TDT 0.6B v2", detail: "NVIDIA · CC BY 4.0. Accurate speech recognition model, converted to Core ML by FluidInference."),
    ]

    static func named(_ id: String) -> Acknowledgement? {
        all.first { $0.id == id }
    }

    var licenseText: String? {
        guard let url = Bundle.main.url(forResource: "Acknowledgement-\(id)", withExtension: "txt") else {
            return nil
        }
        return try? String(contentsOf: url, encoding: .utf8)
    }
}
