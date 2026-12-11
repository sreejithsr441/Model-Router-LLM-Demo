import Foundation
import CoreML

/// Runs the Core ML router model (`PromptRouter.mlpackage` from the Hugging Face repo).
/// Thread-safe: Core ML models can be called from multiple threads.
public final class RouterClassifier: @unchecked Sendable {
    public let config: RouterModelConfig
    let tokenizer: WordPieceTokenizer
    let model: MLModel

    /// - Parameters:
    ///   - modelURL: `.mlpackage` (compiled on first load) or an already compiled `.mlmodelc`.
    ///   - configURL: `router_config.json`
    ///   - vocabURL: `vocab.txt`
    public init(modelURL: URL, configURL: URL, vocabURL: URL,
                computeUnits: MLComputeUnits = .cpuAndNeuralEngine) async throws {
        config = try RouterModelConfig.load(from: configURL)
        tokenizer = try WordPieceTokenizer(vocabURL: vocabURL, maxLength: config.maxLength)
        let compiledURL = modelURL.pathExtension == "mlmodelc"
            ? modelURL
            : try await RouterClassifier.compiledModel(for: modelURL)
        let mlConfig = MLModelConfiguration()
        mlConfig.computeUnits = computeUnits
        model = try MLModel(contentsOf: compiledURL, configuration: mlConfig)
    }

    /// Loads the three files from a bundle (e.g. `Bundle.main` after adding them to your app target).
    public convenience init(bundle: Bundle = .main, modelName: String = "PromptRouter",
                            computeUnits: MLComputeUnits = .cpuAndNeuralEngine) async throws {
        guard let config = bundle.url(forResource: "router_config", withExtension: "json") else {
            throw RouterError.resourceMissing("router_config.json")
        }
        guard let vocab = bundle.url(forResource: "vocab", withExtension: "txt") else {
            throw RouterError.resourceMissing("vocab.txt")
        }
        // Xcode compiles .mlpackage files in an app target to .mlmodelc.
        guard let model = bundle.url(forResource: modelName, withExtension: "mlmodelc")
                ?? bundle.url(forResource: modelName, withExtension: "mlpackage") else {
            throw RouterError.resourceMissing("\(modelName).mlmodelc")
        }
        try await self.init(modelURL: model, configURL: config, vocabURL: vocab, computeUnits: computeUnits)
    }

    /// Probabilities for [onDevice, pcc, frontier].
    public func probabilities(for prompt: String) throws -> [Double] {
        let (ids, mask) = tokenizer.encode(config.modelInput(for: prompt))
        let shape = [1, NSNumber(value: config.maxLength)] as [NSNumber]
        let idArray = try MLMultiArray(shape: shape, dataType: .int32)
        let maskArray = try MLMultiArray(shape: shape, dataType: .int32)
        for i in 0..<config.maxLength {
            idArray[i] = NSNumber(value: ids[i])
            maskArray[i] = NSNumber(value: mask[i])
        }
        let input = try MLDictionaryFeatureProvider(dictionary: [
            "input_ids": MLFeatureValue(multiArray: idArray),
            "attention_mask": MLFeatureValue(multiArray: maskArray),
        ])
        let output = try model.prediction(from: input)
        guard let probs = output.featureValue(for: "probs")?.multiArrayValue, probs.count >= 3 else {
            throw RouterError.modelOutputMissing
        }
        return (0..<3).map { probs[$0].doubleValue }
    }

    /// Compiles an .mlpackage once and caches the result in Application Support.
    static func compiledModel(for packageURL: URL) async throws -> URL {
        let fm = FileManager.default
        let dir = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("RouterSDK", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let attrs = try? fm.attributesOfItem(atPath: packageURL.path)
        let stamp = (attrs?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let cached = dir.appendingPathComponent("\(packageURL.deletingPathExtension().lastPathComponent)-\(Int(stamp)).mlmodelc")
        if fm.fileExists(atPath: cached.path) { return cached }
        let compiled = try await MLModel.compileModel(at: packageURL)
        try? fm.removeItem(at: cached)
        try fm.moveItem(at: compiled, to: cached)
        return cached
    }
}
