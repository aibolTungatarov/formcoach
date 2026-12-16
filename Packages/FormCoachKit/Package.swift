// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FormCoachKit",
    defaultLocalization: "ru",
    platforms: [.iOS("26.0"), .macOS("26.0"), .watchOS("26.0")],
    products: [
        .library(name: "FormEngine", targets: ["FormEngine"]),
        .library(name: "PoseKit", targets: ["PoseKit"]),
        .library(name: "ExerciseML", targets: ["ExerciseML"]),
        // For Tools/ExerciseTrainer and tests only; the app doesn't link it.
        .library(name: "ExerciseTraining", targets: ["ExerciseTraining"]),
        .library(name: "CoachAI", targets: ["CoachAI"]),
        .library(name: "Persistence", targets: ["Persistence"]),
        .library(name: "WorkoutLink", targets: ["WorkoutLink"]),
        .library(name: "Ecosystem", targets: ["Ecosystem"]),
        .library(name: "FeatureUI", targets: ["FeatureUI"]),
    ],
    targets: [
        // Pure Swift: geometry, filtering, rep counting, form rules. No Apple-only frameworks,
        // so it builds and tests on Linux and macOS without a simulator.
        .target(name: "FormEngine"),
        // Camera capture + Vision body pose -> FormEngine.PoseFrame.
        .target(name: "PoseKit", dependencies: ["FormEngine"]),
        // Recognizes the exercise from a window of poses with a Core ML model.
        .target(name: "ExerciseML", dependencies: ["FormEngine"], resources: [.process("Resources")]),
        // Synthetic athletes and the dataset format the model is trained on. Not part of the app.
        .target(name: "ExerciseTraining", dependencies: ["FormEngine", "ExerciseML"]),
        // AI coach: client of the coach server (server/), with a template fallback.
        .target(name: "CoachAI", dependencies: ["FormEngine"]),
        // SwiftData models for workouts, sets and reps.
        .target(name: "Persistence", dependencies: ["FormEngine"]),
        // State of the set in progress, shared by the app, its widget extension and the watch app.
        .target(name: "WorkoutLink", dependencies: ["FormEngine"]),
        // Health, Live Activity and Apple Watch, behind protocols.
        .target(name: "Ecosystem", dependencies: ["FormEngine", "Persistence", "WorkoutLink"]),
        // SwiftUI screens.
        .target(name: "FeatureUI", dependencies: ["FormEngine", "PoseKit", "ExerciseML", "CoachAI", "Persistence", "WorkoutLink", "Ecosystem"]),
        .testTarget(name: "FormEngineTests", dependencies: ["FormEngine"]),
        .testTarget(name: "PoseKitTests", dependencies: ["PoseKit"]),
        .testTarget(name: "ExerciseMLTests", dependencies: ["ExerciseML", "ExerciseTraining", "FormEngine"]),
        .testTarget(name: "PersistenceTests", dependencies: ["Persistence", "FormEngine"]),
        .testTarget(name: "WorkoutLinkTests", dependencies: ["WorkoutLink", "FormEngine"]),
        .testTarget(name: "EcosystemTests", dependencies: ["Ecosystem", "WorkoutLink", "Persistence", "FormEngine"]),
        .testTarget(name: "FeatureUITests", dependencies: ["FeatureUI", "ExerciseML", "Ecosystem", "WorkoutLink", "CoachAI", "Persistence", "PoseKit", "FormEngine"]),
        .testTarget(name: "CoachAITests", dependencies: ["CoachAI", "FormEngine"]),
    ]
)
