// swift-tools-version: 6.0
import PackageDescription

// A separate package, because Create ML exists only on macOS: the app's package also builds for
// iOS and watchOS.
let package = Package(
    name: "ExerciseTrainer",
    platforms: [.macOS("26.0")],
    dependencies: [.package(path: "../../Packages/FormCoachKit")],
    targets: [
        .executableTarget(
            name: "exercise-trainer",
            dependencies: [
                .product(name: "FormEngine", package: "FormCoachKit"),
                .product(name: "PoseKit", package: "FormCoachKit"),
                .product(name: "ExerciseML", package: "FormCoachKit"),
                .product(name: "ExerciseTraining", package: "FormCoachKit"),
            ]
        ),
    ]
)
