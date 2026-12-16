import ExerciseML
import ExerciseTraining
import FormEngine
import Foundation
import PoseKit

/// Turns labeled videos into pose recordings, with the same Vision request the app uses.
/// Only joint coordinates are written; the pictures are not kept.
enum VideoExtraction {
    private static let videoTypes: Set<String> = ["mov", "mp4", "m4v"]

    static func run(folder: URL, output: URL) async throws {
        var recordings: [PoseRecording] = []
        for label in ExerciseLabel.allCases {
            for subject in contents(of: folder.appending(path: label.rawValue)).filter(\.hasDirectoryPath) {
                for video in contents(of: subject) where videoTypes.contains(video.pathExtension.lowercased()) {
                    let recording = try await extract(video, label: label, subject: subject.lastPathComponent)
                    let found = recording.frames.filter { !$0.joints.isEmpty }.count
                    print("\(label.rawValue)/\(recording.subject)/\(recording.detail): a person in \(found) of \(recording.frames.count) frames")
                    recordings.append(recording)
                }
            }
        }
        guard !recordings.isEmpty else {
            throw Failure("no videos in \(folder.path)/<label>/<subject>/")
        }
        try JSONEncoder().encode(recordings).write(to: output)
        print("Wrote \(recordings.count) recordings to \(output.path)")
    }

    private static func contents(of folder: URL) -> [URL] {
        let files = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles
        )
        return (files ?? []).sorted { $0.path < $1.path }
    }

    private static func extract(_ video: URL, label: ExerciseLabel, subject: String) async throws -> PoseRecording {
        let provider = VideoFilePoseProvider(url: video)
        try await provider.start()
        var frames: [PoseFrame] = []
        for await frame in provider.frames { frames.append(frame) }
        return PoseRecording(
            label: label, subject: subject, detail: video.lastPathComponent, isSynthetic: false,
            aspectRatio: provider.imageAspectRatio ?? 1, frames: frames
        )
    }
}
