import Foundation

/// The Parakeet model files, pinned to an exact Hugging Face commit and
/// verified file by file against the hashes compiled in here. The CoreML
/// conversion comes from FluidInference/parakeet-tdt-0.6b-v2-coreml (the int8
/// encoder FluidAudio loads for v2); a moved branch or a swapped file fails
/// the install instead of changing the model. The vocabulary is stored twice:
/// in `model/`, where FluidAudio loads it, and in `tokenizer/`, which every
/// installed model must have.
enum OpenCastPinnedWhisperModelManifest {
    static let baseURL = URL(string: "https://huggingface.co")!
    static let parakeetRevision = "ee09c569f73759e6d44c9bd16766f477b2b36d39"

    private static let prefix = "/FluidInference/parakeet-tdt-0.6b-v2-coreml/resolve/\(parakeetRevision)"

    static let current = RemoteWhisperModelManifest(
        schemaVersion: 1,
        generatedAt: "2026-12-07T00:00:00Z",
        models: [parakeetV2]
    )

    static let parakeetV2 = RemoteWhisperModel(
        modelID: "parakeet-tdt-0.6b-v2",
        version: "ee09c56-v1",
        modelFolder: "model",
        tokenizerFolder: "tokenizer",
        totalByteCount: 464432009,
        treeSHA256: "a477e0342ff537ace9c7bdfc9ea33777afb5d1dea440507c9b14b37c5e62c0fd",
        files: [
            file(
                "model/Decoder.mlmodelc/analytics/coremldata.bin",
                "\(prefix)/Decoder.mlmodelc/analytics/coremldata.bin",
                byteCount: 243,
                sha256: "46de1a6fe2e49d19a2125bc91acf020df7f2aea84ba821532aade8427a440b05",
                contentType: "application/octet-stream"
            ),
            file(
                "model/Decoder.mlmodelc/coremldata.bin",
                "\(prefix)/Decoder.mlmodelc/coremldata.bin",
                byteCount: 554,
                sha256: "d200ca07694a347f6d02a3886a062ae839831e094e443222f2e48a14945966a8",
                contentType: "application/octet-stream"
            ),
            file(
                "model/Decoder.mlmodelc/metadata.json",
                "\(prefix)/Decoder.mlmodelc/metadata.json",
                byteCount: 3427,
                sha256: "90a279b822496316458febc0ce761ab05954fadd9d66aa97bea077a35fc8f2b2",
                contentType: "application/json; charset=utf-8"
            ),
            file(
                "model/Decoder.mlmodelc/model.mil",
                "\(prefix)/Decoder.mlmodelc/model.mil",
                byteCount: 13106,
                sha256: "7b95a5a6b672c652000348a67b6d4d92bb8e176b978c6666fe73c28a4d7ec579",
                contentType: "application/octet-stream"
            ),
            file(
                "model/Decoder.mlmodelc/weights/weight.bin",
                "\(prefix)/Decoder.mlmodelc/weights/weight.bin",
                byteCount: 14429952,
                sha256: "27d26890221d82322c1092fd99d7b40578e435d5cf4b83c887c42603caf97aba",
                contentType: "application/octet-stream"
            ),
            file(
                "model/Encoder.mlmodelc/analytics/coremldata.bin",
                "\(prefix)/Encoder.mlmodelc/analytics/coremldata.bin",
                byteCount: 243,
                sha256: "42e638870d73f26b332918a3496ce36793fbb413a81cbd3d16ba01328637a105",
                contentType: "application/octet-stream"
            ),
            file(
                "model/Encoder.mlmodelc/coremldata.bin",
                "\(prefix)/Encoder.mlmodelc/coremldata.bin",
                byteCount: 485,
                sha256: "4def7aa848599ad0e17a8b9a982edcdbf33cf92e1f4b798de32e2ca0bc74b030",
                contentType: "application/octet-stream"
            ),
            file(
                "model/Encoder.mlmodelc/metadata.json",
                "\(prefix)/Encoder.mlmodelc/metadata.json",
                byteCount: 2926,
                sha256: "58222fbc48c13c49d9715567803cd50cb9c23e4360462e0f8ffcea59a2c73c63",
                contentType: "application/json; charset=utf-8"
            ),
            file(
                "model/Encoder.mlmodelc/model.mil",
                "\(prefix)/Encoder.mlmodelc/model.mil",
                byteCount: 959769,
                sha256: "ed7b19156ca29fa7dfd6891deb9fda4b0e8893f68597c985d135736546a43808",
                contentType: "application/octet-stream"
            ),
            file(
                "model/Encoder.mlmodelc/weights/weight.bin",
                "\(prefix)/Encoder.mlmodelc/weights/weight.bin",
                byteCount: 445187200,
                sha256: "4adc7ad44f9d05e1bffeb2b06d3bb02861a5c7602dff63a6b494aed3bf8a6c3e",
                contentType: "application/octet-stream"
            ),
            file(
                "model/JointDecision.mlmodelc/analytics/coremldata.bin",
                "\(prefix)/JointDecision.mlmodelc/analytics/coremldata.bin",
                byteCount: 243,
                sha256: "f1183ba213bb94a918c8d2cad19ab045320618f97f6ca662245b3936d7b090f7",
                contentType: "application/octet-stream"
            ),
            file(
                "model/JointDecision.mlmodelc/coremldata.bin",
                "\(prefix)/JointDecision.mlmodelc/coremldata.bin",
                byteCount: 534,
                sha256: "e2c6752f1c8cf2d3f6f26ec93195c9bfa759ad59edf9f806696a138154f96f11",
                contentType: "application/octet-stream"
            ),
            file(
                "model/JointDecision.mlmodelc/metadata.json",
                "\(prefix)/JointDecision.mlmodelc/metadata.json",
                byteCount: 2936,
                sha256: "ba8d309417b9acd4a175fdb15687de6a941db2f5b06666a60e7cf3cc8e2d3c3c",
                contentType: "application/json; charset=utf-8"
            ),
            file(
                "model/JointDecision.mlmodelc/model.mil",
                "\(prefix)/JointDecision.mlmodelc/model.mil",
                byteCount: 9722,
                sha256: "93bf82042235127cb81ab537dcae47a1c2e7e242ce4ffdaf772981b45eedc4f0",
                contentType: "application/octet-stream"
            ),
            file(
                "model/JointDecision.mlmodelc/weights/weight.bin",
                "\(prefix)/JointDecision.mlmodelc/weights/weight.bin",
                byteCount: 3453388,
                sha256: "ca22a65903a05e64137677da608077578a8606090a598abf4875fa6199aaa19d",
                contentType: "application/octet-stream"
            ),
            file(
                "model/Preprocessor.mlmodelc/analytics/coremldata.bin",
                "\(prefix)/Preprocessor.mlmodelc/analytics/coremldata.bin",
                byteCount: 243,
                sha256: "03ab3c1327a054c54c07a40325db967ec574f2c91dcc8192bfa44aa561bcf2d8",
                contentType: "application/octet-stream"
            ),
            file(
                "model/Preprocessor.mlmodelc/coremldata.bin",
                "\(prefix)/Preprocessor.mlmodelc/coremldata.bin",
                byteCount: 494,
                sha256: "d88ea1fc349459c9e100d6a96688c5b29a1f0d865f544be103001724b986b6d6",
                contentType: "application/octet-stream"
            ),
            file(
                "model/Preprocessor.mlmodelc/metadata.json",
                "\(prefix)/Preprocessor.mlmodelc/metadata.json",
                byteCount: 2974,
                sha256: "fb16c581ff5e1b962e7cb2181ed892cd32f9f84c12b6e80ff3e089f28e35bcbb",
                contentType: "application/json; charset=utf-8"
            ),
            file(
                "model/Preprocessor.mlmodelc/model.mil",
                "\(prefix)/Preprocessor.mlmodelc/model.mil",
                byteCount: 27166,
                sha256: "3e06d16fd061294c8a75be68c43a3b1ed1f593d4a9c35249e9cdbccadc59721e",
                contentType: "application/octet-stream"
            ),
            file(
                "model/Preprocessor.mlmodelc/weights/weight.bin",
                "\(prefix)/Preprocessor.mlmodelc/weights/weight.bin",
                byteCount: 298880,
                sha256: "a5f7df6c7f47147ae9486fe18cc7792f9a44d093ec3c6a11e91ef2dc363c48dc",
                contentType: "application/octet-stream"
            ),
            file(
                "model/parakeet_vocab.json",
                "\(prefix)/parakeet_vocab.json",
                byteCount: 18762,
                sha256: "57019fe3c745772ca83a1b048a4bb951cd51329504ea33d4d83316b96e279a97",
                contentType: "application/json; charset=utf-8"
            ),
            file(
                "tokenizer/parakeet_vocab.json",
                "\(prefix)/parakeet_vocab.json",
                byteCount: 18762,
                sha256: "57019fe3c745772ca83a1b048a4bb951cd51329504ea33d4d83316b96e279a97",
                contentType: "application/json; charset=utf-8"
            )
        ]
    )

    private static func file(
        _ path: String,
        _ urlPath: String,
        byteCount: Int64,
        sha256: String,
        contentType: String
    ) -> RemoteWhisperModelFile {
        RemoteWhisperModelFile(
            path: path,
            urlPath: urlPath,
            byteCount: byteCount,
            sha256: sha256,
            contentType: contentType
        )
    }
}
