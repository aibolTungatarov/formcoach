import SwiftUI
import FormEngine

private struct Bone: Sendable {
    let from: Joint
    let to: Joint
}

private let skeletonBones: [Bone] = [
    // Head
    Bone(from: .nose, to: .neck),
    Bone(from: .leftEar, to: .leftEye), Bone(from: .leftEye, to: .nose),
    Bone(from: .rightEar, to: .rightEye), Bone(from: .rightEye, to: .nose),
    // Torso
    Bone(from: .neck, to: .leftShoulder), Bone(from: .neck, to: .rightShoulder),
    Bone(from: .neck, to: .root),
    Bone(from: .leftShoulder, to: .leftHip), Bone(from: .rightShoulder, to: .rightHip),
    Bone(from: .root, to: .leftHip), Bone(from: .root, to: .rightHip),
    // Arms
    Bone(from: .leftShoulder, to: .leftElbow), Bone(from: .leftElbow, to: .leftWrist),
    Bone(from: .rightShoulder, to: .rightElbow), Bone(from: .rightElbow, to: .rightWrist),
    // Legs
    Bone(from: .leftHip, to: .leftKnee), Bone(from: .leftKnee, to: .leftAnkle),
    Bone(from: .rightHip, to: .rightKnee), Bone(from: .rightKnee, to: .rightAnkle),
]

/// Draws a `PoseFrame` (normalized, top-left origin) over the view's bounds.
/// With `imageAspectRatio` the pose is laid out like an aspect-filled camera preview of the same
/// size; without it the normalized points are stretched over the bounds.
/// Joints in `problemJoints`, and bones touching them, are drawn in red.
public struct SkeletonOverlay: View {
    public var frame: PoseFrame?
    public var problemJoints: Set<Joint>
    public var lineWidth: CGFloat
    public var minConfidence: Double
    /// Width / height of the image the pose was detected in.
    public var imageAspectRatio: Double?

    public init(
        frame: PoseFrame?,
        problemJoints: Set<Joint> = [],
        lineWidth: CGFloat = 5,
        minConfidence: Double = 0.3,
        imageAspectRatio: Double? = nil
    ) {
        self.frame = frame
        self.problemJoints = problemJoints
        self.lineWidth = lineWidth
        self.minConfidence = minConfidence
        self.imageAspectRatio = imageAspectRatio
    }

    public var body: some View {
        let frame = self.frame
        let problems = problemJoints
        let width = lineWidth
        let minConfidence = self.minConfidence
        let imageAspectRatio = self.imageAspectRatio

        Canvas { context, size in
            guard let frame else { return }
            let mapping = OverlayMapping(imageAspectRatio: imageAspectRatio, viewSize: size)

            func point(_ joint: Joint) -> CGPoint? {
                guard let p = frame.point(joint, minConfidence: minConfidence) else { return nil }
                return mapping.viewPoint(p)
            }

            let normal = Color.green
            let bad = Color.red

            for bone in skeletonBones {
                guard let a = point(bone.from), let b = point(bone.to) else { continue }
                var path = Path()
                path.move(to: a)
                path.addLine(to: b)
                let isProblem = problems.contains(bone.from) || problems.contains(bone.to)
                context.stroke(
                    path,
                    with: .color((isProblem ? bad : normal).opacity(0.9)),
                    style: StrokeStyle(lineWidth: width, lineCap: .round)
                )
            }

            for joint in Joint.allCases {
                guard let center = point(joint) else { continue }
                let isProblem = problems.contains(joint)
                if isProblem {
                    let halo = width * 3.2
                    context.fill(
                        Path(ellipseIn: CGRect(x: center.x - halo / 2, y: center.y - halo / 2, width: halo, height: halo)),
                        with: .color(bad.opacity(0.35))
                    )
                }
                let radius = width * (isProblem ? 1.3 : 0.9)
                context.fill(
                    Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
                    with: .color(isProblem ? bad : .white)
                )
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

#Preview("Squat bottom, knees flagged") {
    SkeletonOverlay(
        frame: DemoData.squatFrame(phase: 0.5),
        problemJoints: [.leftKnee, .rightKnee]
    )
    .background(.black)
}
