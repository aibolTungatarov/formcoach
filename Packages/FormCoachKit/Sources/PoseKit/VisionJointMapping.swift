// Mapping between Vision's body pose joints (Swift Vision API, iOS 18+) and FormEngine.Joint.
// The pure coordinate conversion lives in PoseCoordinates.swift so it can be tested without Vision.

#if canImport(Vision)
import CoreGraphics
import Foundation
import FormEngine
import Vision

extension FormEngine.Joint {
    /// Creates the FormEngine joint for a Vision joint name; `nil` for joints FormEngine does not track.
    public init?(vision name: HumanBodyPoseObservation.JointName) {
        switch name {
        case .nose: self = .nose
        case .leftEye: self = .leftEye
        case .rightEye: self = .rightEye
        case .leftEar: self = .leftEar
        case .rightEar: self = .rightEar
        case .neck: self = .neck
        case .leftShoulder: self = .leftShoulder
        case .rightShoulder: self = .rightShoulder
        case .leftElbow: self = .leftElbow
        case .rightElbow: self = .rightElbow
        case .leftWrist: self = .leftWrist
        case .rightWrist: self = .rightWrist
        case .root: self = .root
        case .leftHip: self = .leftHip
        case .rightHip: self = .rightHip
        case .leftKnee: self = .leftKnee
        case .rightKnee: self = .rightKnee
        case .leftAnkle: self = .leftAnkle
        case .rightAnkle: self = .rightAnkle
        @unknown default: return nil
        }
    }

    /// The Vision joint name for this joint.
    public var visionJointName: HumanBodyPoseObservation.JointName {
        switch self {
        case .nose: .nose
        case .leftEye: .leftEye
        case .rightEye: .rightEye
        case .leftEar: .leftEar
        case .rightEar: .rightEar
        case .neck: .neck
        case .leftShoulder: .leftShoulder
        case .rightShoulder: .rightShoulder
        case .leftElbow: .leftElbow
        case .rightElbow: .rightElbow
        case .leftWrist: .leftWrist
        case .rightWrist: .rightWrist
        case .root: .root
        case .leftHip: .leftHip
        case .rightHip: .rightHip
        case .leftKnee: .leftKnee
        case .rightKnee: .rightKnee
        case .leftAnkle: .leftAnkle
        case .rightAnkle: .rightAnkle
        }
    }
}

extension PoseFrame {
    /// Converts a Vision observation into a FormEngine frame with top-left normalized points.
    public init(
        observation: HumanBodyPoseObservation,
        timestamp: TimeInterval,
        mirrored: Bool = false,
        minimumConfidence: Double = 0
    ) {
        var raw: [FormEngine.Joint: (x: Double, y: Double, confidence: Double)] = [:]
        for (name, visionJoint) in observation.allJoints(in: nil) {
            guard let joint = FormEngine.Joint(vision: name) else { continue }
            raw[joint] = (
                x: Double(visionJoint.location.x),
                y: Double(visionJoint.location.y),
                confidence: Double(visionJoint.confidence)
            )
        }
        self = PoseCoordinates.frame(
            timestamp: timestamp,
            visionJoints: raw,
            mirrored: mirrored,
            minimumConfidence: minimumConfidence
        )
    }
}
#endif
