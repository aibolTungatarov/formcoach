import ExerciseML
import ExerciseTraining
import Foundation

@main
enum ExerciseTrainer {
    static let usage = """
    Trains the exercise classifier. See docs/ML.md.

    exercise-trainer extract <videos folder> <output.json>
        Finds poses in labeled videos with Vision. Expected folders:
        <videos folder>/<squat|pushUp|lunge|other>/<subject>/<any name>.mov

    exercise-trainer train <model.mlmodel> <report.md> [--recordings <file.json>]... [--no-synthetic] [--test]
        Trains on synthetic athletes and, if given, on extracted recordings, and evaluates on
        subjects that were not used for training: the validation ones, or with --test, for the
        finished model, the test ones.

    exercise-trainer preview <output.svg>
        Draws examples of the synthetic movements.
    """

    static func main() async {
        var arguments = Array(CommandLine.arguments.dropFirst())
        do {
            switch arguments.isEmpty ? "" : arguments.removeFirst() {
            case "extract" where arguments.count == 2:
                try await VideoExtraction.run(
                    folder: URL(filePath: arguments[0]), output: URL(filePath: arguments[1])
                )
            case "train" where arguments.count >= 2:
                try Training(arguments: arguments).run()
            case "preview" where arguments.count == 1:
                try Preview.write(to: URL(filePath: arguments[0]))
            default:
                print(usage)
                exit(2)
            }
        } catch {
            FileHandle.standardError.write(Data("error: \(error)\n".utf8))
            exit(1)
        }
    }
}

struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}
