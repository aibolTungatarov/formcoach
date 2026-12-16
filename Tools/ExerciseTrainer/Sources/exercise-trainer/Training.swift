import CoreML
import CreateML
import ExerciseML
import ExerciseTraining
import Foundation
import TabularData

struct Training {
    private struct Sample {
        let label: ExerciseLabel
        let features: PoseWindowFeatures
    }

    private let modelURL: URL
    private let reportURL: URL
    private var recordingFiles: [URL] = []
    private var usesSynthetic = true
    /// Test results are for the finished model only: choosing settings by them would make them
    /// look better than they are.
    private var reportsTest = false

    init(arguments: [String]) throws {
        modelURL = URL(filePath: arguments[0])
        reportURL = URL(filePath: arguments[1])
        var rest = arguments.dropFirst(2)
        while let option = rest.popFirst() {
            switch option {
            case "--recordings":
                guard let path = rest.popFirst() else { throw Failure("--recordings needs a file") }
                recordingFiles.append(URL(filePath: path))
            case "--no-synthetic": usesSynthetic = false
            case "--test": reportsTest = true
            default: throw Failure("unknown option \(option)")
            }
        }
        if !usesSynthetic, recordingFiles.isEmpty { throw Failure("--no-synthetic needs --recordings") }
    }

    func run() throws {
        let real = try recordingFiles.flatMap { try JSONDecoder().decode([PoseRecording].self, from: Data(contentsOf: $0)) }
        let realSplit = RealSplit(real)

        print("Preparing data…")
        var training = Self.samples(realSplit.training)
        var validation = Self.samples(realSplit.validation)
        if usesSynthetic {
            training += Self.synthetic(.training).flatMap(Self.samples)
            validation += Self.synthetic(.validation).flatMap(Self.samples)
            validation += Self.synthetic(.hardValidation).flatMap(Self.samples)
        }
        guard !training.isEmpty, !validation.isEmpty else {
            throw Failure("not enough subjects: real recordings need at least 5, so that each split has its own")
        }

        print("Training on \(training.count) windows, \(validation.count) for validation…")
        let model = try MLBoostedTreeClassifier(
            trainingData: Self.table(training),
            targetColumn: "label",
            featureColumns: PoseWindowFeatures.names,
            parameters: .init(
                validation: .dataFrame(Self.table(validation)),
                maxDepth: 5, maxIterations: 80, minLossReduction: 0, minChildWeight: 4, randomSeed: 42,
                stepSize: 0.2, earlyStoppingRounds: 10, rowSubsample: 0.8, columnSubsample: 0.7
            )
        )
        let origin = usesSynthetic ? (real.isEmpty ? "synthetic poses only" : "synthetic and real poses") : "real poses"
        try model.write(to: modelURL, metadata: MLModelMetadata(
            author: "FormCoach",
            shortDescription: "Recognizes squats, push-ups and lunges in 3 seconds of body poses. Trained on \(origin).",
            version: "1"
        ))

        // Evaluated the way the app runs it: through Core ML, not through Create ML's own metrics.
        let compiled = try MLModel.compileModel(at: modelURL)
        defer { try? FileManager.default.removeItem(at: compiled) }
        let classifier = try CoreMLExerciseClassifier(compiledModelURL: compiled)
        var report = [
            "<!-- Written by Tools/ExerciseTrainer; do not edit. -->",
            "Trained on \(origin): \(training.count) windows; \(validation.count) validation windows.",
        ]
        if usesSynthetic {
            let splits: [(SyntheticDataset.Split, String)] = reportsTest
                ? [
                    (.test, "Synthetic test: held-out subjects"),
                    (.hardTest, "Synthetic hard test: held-out subjects, bad camera angles and a noisy detector"),
                    (.unseenTest, "Synthetic test of unseen movements: kinds that never occur in training"),
                ] : [
                    (.validation, "Synthetic validation"),
                    (.hardValidation, "Synthetic hard validation"),
                    (.unseenValidation, "Synthetic validation with unseen movements"),
                ]
            for (split, title) in splits {
                report.append(try Self.evaluate(classifier, title, Self.synthetic(split)))
            }
        }
        let realRecordings = reportsTest ? realSplit.test : realSplit.validation
        if !realRecordings.isEmpty {
            report.append(try Self.evaluate(
                classifier, "Real videos: held-out subjects (\(reportsTest ? "test" : "validation"))", [realRecordings]
            ))
        }
        let text = report.joined(separator: "\n\n") + "\n"
        try Data(text.utf8).write(to: reportURL)
        print(text)
    }

    // MARK: - Data

    /// Real recordings by subject: 60% training, 20% validation, 20% test.
    private struct RealSplit {
        var training: [PoseRecording] = [], validation: [PoseRecording] = [], test: [PoseRecording] = []

        init(_ recordings: [PoseRecording]) {
            var random = SeededGenerator(seed: 7)
            let subjects = Set(recordings.map(\.subject)).sorted().shuffled(using: &random)
            let position = Dictionary(uniqueKeysWithValues: subjects.enumerated().map { ($1, $0) })
            for recording in recordings {
                switch position[recording.subject]! % 5 {
                case 3: validation.append(recording)
                case 4: test.append(recording)
                default: training.append(recording)
                }
            }
        }
    }

    /// Lazily, one subject at a time: all frames together would need gigabytes.
    private static func synthetic(_ split: SyntheticDataset.Split) -> some Sequence<[PoseRecording]> {
        (0..<split.defaultSubjects).lazy.map { SyntheticDataset.recordings(split, subject: $0) }
    }

    private static func samples(_ recordings: [PoseRecording]) -> [Sample] {
        recordings.flatMap { recording in recording.windows().map { Sample(label: recording.label, features: $0) } }
    }

    private static func table(_ samples: [Sample]) -> DataFrame {
        var table = DataFrame()
        table.append(column: Column(name: "label", contents: samples.map(\.label.rawValue)))
        for (index, name) in PoseWindowFeatures.names.enumerated() {
            table.append(column: Column(name: name, contents: samples.map { $0.features.values[index] }))
        }
        return table
    }

    // MARK: - Evaluation

    private static func evaluate(
        _ classifier: CoreMLExerciseClassifier, _ title: String, _ subjects: some Sequence<[PoseRecording]>
    ) throws -> String {
        var matrix = ConfusionMatrix()
        var selections: [ExerciseLabel: (right: Int, wrong: Int, none: Int)] = [:]
        var falseAlarms: [String: Int] = [:]
        var subjectCount = 0
        for recordings in subjects {
            subjectCount += Set(recordings.map(\.subject)).count
            for recording in recordings {
                for window in recording.windows() {
                    guard let prediction = try classifier.classify(window) else { continue }
                    matrix.add(actual: recording.label, predicted: prediction.label)
                }
                // The whole recording, as the detection screen sees it.
                var selector = ExerciseSelector(classifier: classifier)
                var selected: ExerciseLabel?
                for frame in recording.frames where selected == nil {
                    selected = try selector.process(frame, aspectRatio: recording.aspectRatio).map(ExerciseLabel.init)
                }
                var counts = selections[recording.label] ?? (0, 0, 0)
                if selected == nil {
                    counts.none += 1
                } else if selected == recording.label {
                    counts.right += 1
                } else {
                    counts.wrong += 1
                    falseAlarms["\(recording.detail) → \(selected!.rawValue)", default: 0] += 1
                }
                selections[recording.label] = counts
            }
        }
        var lines = [
            "### \(title)", "",
            "\(subjectCount) subjects, \(matrix.total) windows, accuracy **\(String(format: "%.1f%%", (matrix.accuracy ?? 0) * 100))**.", "",
            matrix.markdown, "",
            "Automatic selection (confidence threshold and agreement as in the app), per recording:", "",
            "| recording | selected correctly | selected wrongly | nothing selected |", "|---|---:|---:|---:|",
        ]
        for label in ExerciseLabel.allCases {
            guard let counts = selections[label] else { continue }
            let right = label == .other ? "–" : String(counts.right)
            lines.append("| **\(label.rawValue)** | \(right) | \(counts.wrong) | \(counts.none) |")
        }
        if !falseAlarms.isEmpty {
            let worst = falseAlarms.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(6)
            lines += ["", "Most frequent wrong selections: " + worst.map { "\($0.key) (\($0.value))" }.joined(separator: ", ") + "."]
        }
        return lines.joined(separator: "\n")
    }
}
