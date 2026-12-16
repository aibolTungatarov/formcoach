#if os(iOS)
import AVFoundation
import PoseKit
import SwiftUI

/// Live picture of a running `CameraPoseProvider`, aspect-filled, mirrored for the front camera.
///
/// It also measures the rotation that makes the picture upright and passes it to the provider, so
/// that poses are detected in exactly the image the user sees.
struct CameraPreview: UIViewRepresentable {
    let camera: CameraPoseProvider
    /// The active camera, from `CameraPoseProvider.State`.
    let position: CameraPoseProvider.Position

    func makeUIView(context: Context) -> PreviewView {
        PreviewView()
    }

    func updateUIView(_ view: PreviewView, context: Context) {
        view.show(camera, position: position)
    }

    static func dismantleUIView(_ view: PreviewView, coordinator: ()) {
        view.previewLayer.session = nil
    }

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

        var previewLayer: AVCaptureVideoPreviewLayer {
            // Guaranteed by `layerClass`.
            layer as! AVCaptureVideoPreviewLayer
        }

        private var camera: CameraPoseProvider?
        private var position: CameraPoseProvider.Position?
        private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
        private var rotationObservation: NSKeyValueObservation?

        func show(_ camera: CameraPoseProvider, position: CameraPoseProvider.Position) {
            guard camera !== self.camera || position != self.position else { return }
            if camera !== self.camera {
                previewLayer.videoGravity = .resizeAspectFill
                camera.connectPreview(previewLayer)
            }
            self.camera = camera
            self.position = position
            trackRotation()
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            trackRotation()
        }

        /// Follows the device rotation for the active camera. The coordinator only works for a
        /// layer that is on screen, and each camera needs its own.
        private func trackRotation() {
            rotationObservation = nil
            rotationCoordinator = nil
            guard window != nil, let position, let device = CameraPoseProvider.device(for: position) else { return }
            let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: previewLayer)
            rotationCoordinator = coordinator
            rotationObservation = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview) { [weak self] _, _ in
                // AVFoundation documents that this property changes on the main queue.
                MainActor.assumeIsolated { self?.applyRotation() }
            }
            applyRotation()
        }

        private func applyRotation() {
            guard let camera, let position, let rotationCoordinator else { return }
            let angle = rotationCoordinator.videoRotationAngleForHorizonLevelPreview
            if let connection = previewLayer.connection {
                if connection.isVideoRotationAngleSupported(angle) {
                    connection.videoRotationAngle = angle
                }
                if connection.isVideoMirroringSupported {
                    connection.automaticallyAdjustsVideoMirroring = false
                    connection.isVideoMirrored = position == .front
                }
            }
            Task { await camera.setVideoRotationAngle(Double(angle)) }
        }
    }
}
#endif
