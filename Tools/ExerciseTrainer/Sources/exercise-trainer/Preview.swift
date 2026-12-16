import ExerciseML
import ExerciseTraining
import FormEngine
import Foundation

/// Draws generated athletes, to check by eye that the movements look like what they are called.
enum Preview {
    private static let bones: [(Joint, Joint)] = [
        (.nose, .neck), (.neck, .root),
        (.neck, .leftShoulder), (.leftShoulder, .leftElbow), (.leftElbow, .leftWrist),
        (.neck, .rightShoulder), (.rightShoulder, .rightElbow), (.rightElbow, .rightWrist),
        (.root, .leftHip), (.leftHip, .leftKnee), (.leftKnee, .leftAnkle),
        (.root, .rightHip), (.rightHip, .rightKnee), (.rightKnee, .rightAnkle),
    ]

    /// One row per kind of movement, six moments half a second apart.
    static func write(to output: URL) throws {
        var examples: [String: PoseRecording] = [:]
        for subject in 0..<40 {
            for recording in SyntheticDataset.recordings(.training, subject: subject) where examples[recording.detail] == nil {
                examples[recording.detail] = recording
            }
        }
        let rows = examples.values.sorted { ($0.label == .other ? 1 : 0, $0.detail) < ($1.label == .other ? 1 : 0, $1.detail) }
        let cell = 100.0, columns = 6, half = (rows.count + 1) / 2
        let width = (cell * Double(columns) + 110) * 2, height = cell * Double(half)
        var svg = #"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 \#(width) \#(height)" font-family="Helvetica" font-size="13"><rect width="100%" height="100%" fill="white"/>"#
        for (index, recording) in rows.enumerated() {
            let left = index < half ? 0 : width / 2, top = Double(index % half) * cell
            svg += #"<text x="\#(left + 6)" y="\#(top + cell / 2)">\#(recording.detail)</text>"#
            for column in 0..<columns {
                let time = 1 + Double(column) * 0.5
                guard let frame = recording.frames.first(where: { $0.timestamp >= time }) else { continue }
                let x = left + 110 + Double(column) * cell
                let aspect = recording.aspectRatio
                let scale = (cell - 8) / max(aspect, 1)
                svg += #"<rect x="\#(x + 4)" y="\#(top + 4)" width="\#(aspect * scale)" height="\#(scale)" fill="rgb(242,242,245)"/>"#
                for (a, b) in bones {
                    guard let a = frame.joints[a], let b = frame.joints[b] else { continue }
                    let color = recording.label == .other ? "rgb(138,90,0)" : "rgb(10,125,56)"
                    svg += #"<line x1="\#(x + 4 + a.location.x * aspect * scale)" y1="\#(top + 4 + a.location.y * scale)" x2="\#(x + 4 + b.location.x * aspect * scale)" y2="\#(top + 4 + b.location.y * scale)" stroke="\#(color)" stroke-width="2" stroke-linecap="round"/>"#
                }
            }
        }
        try Data((svg + "</svg>").utf8).write(to: output)
    }
}
