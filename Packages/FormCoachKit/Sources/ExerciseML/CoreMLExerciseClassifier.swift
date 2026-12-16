#if canImport(CoreML)
import CoreML
import FormEngine
import Foundation

/// The bundled Core ML model: a boosted tree over `PoseWindowFeatures`.
/// `Tools/ExerciseTrainer` trains it; see docs/ML.md.
public struct CoreMLExerciseClassifier: ExerciseClassifier {
    public enum LoadingError: Error {
        case modelNotFound
    }

    static let labelOutput = "label"
    static let probabilityOutput = "labelProbability"

    private let model: MLModel

    /// Loads the model that ships with the package.
    public init() throws {
        // Xcode compiles the .mlmodel resource into .mlmodelc.
        guard let url = Bundle.module.url(forResource: "ExerciseWindowModel", withExtension: "mlmodelc") else {
            throw LoadingError.modelNotFound
        }
        try self.init(compiledModelURL: url)
    }

    public init(compiledModelURL: URL) throws {
        let configuration = MLModelConfiguration()
        // A small tree: moving it to another processor would cost more than running it.
        configuration.computeUnits = .cpuOnly
        model = try MLModel(contentsOf: compiledModelURL, configuration: configuration)
    }

    public func classify(_ window: [PoseFrame], aspectRatio: Double) throws -> ExercisePrediction? {
        guard let features = PoseWindowFeatures(window, aspectRatio: aspectRatio) else { return nil }
        return try classify(features)
    }

    public func classify(_ features: PoseWindowFeatures) throws -> ExercisePrediction? {
        let input = try MLDictionaryFeatureProvider(
            dictionary: Dictionary(uniqueKeysWithValues: zip(PoseWindowFeatures.names, features.values))
        )
        let output = try model.prediction(from: input)
        guard let name = output.featureValue(for: Self.labelOutput)?.stringValue,
              let label = ExerciseLabel(rawValue: name),
              let confidence = output.featureValue(for: Self.probabilityOutput)?.dictionaryValue[name]
        else { return nil }
        return ExercisePrediction(label: label, confidence: confidence.doubleValue)
    }
}
#endif
