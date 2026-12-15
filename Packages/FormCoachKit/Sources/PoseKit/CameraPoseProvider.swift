#if canImport(AVFoundation) && canImport(Vision)
import AVFoundation
import Dispatch
import FormEngine
import Foundation
import Synchronization

/// Live camera pose provider: `AVCaptureSession` -> Vision -> `PoseFrame`.
///
/// - Show the picture by passing a preview layer to `connectPreview(_:)`, and report the layer's
///   rotation angle with `setVideoRotationAngle(_:)`. Poses then share the preview's coordinate space.
/// - Poses from the front camera are mirrored here, and only here, to match the mirrored preview.
/// - `states` reports interruptions, the active camera and thermal throttling.
///
/// The actor runs on its own serial queue, because configuring and starting an
/// `AVCaptureSession` blocks and must not happen on the cooperative thread pool or the main thread.
public actor CameraPoseProvider: PoseProvider {
    public enum Position: Sendable {
        case front, back

        public var opposite: Position { self == .front ? .back : .front }

        var avPosition: AVCaptureDevice.Position { self == .front ? .front : .back }
    }

    /// Why the running camera currently gives no images.
    public enum Interruption: Sendable, Equatable {
        /// Another app or a call uses the camera.
        case inUseByAnotherApp
        /// The system stopped the camera because the device is too hot.
        case overheated
        /// Any other reason, e.g. the app is in the background.
        case other
    }

    public struct State: Sendable, Equatable {
        public var position: Position
        public var interruption: Interruption?
        /// Detection runs at a reduced rate because the device is hot.
        public var isThrottled = false
    }

    private nonisolated let sessionQueue = DispatchSerialQueue(label: "dev.aibol.formcoach.camera.session")
    public nonisolated var unownedExecutor: UnownedSerialExecutor { sessionQueue.asUnownedSerialExecutor() }

    public nonisolated let frames: AsyncStream<PoseFrame>
    private let continuation: AsyncStream<PoseFrame>.Continuation

    /// State changes, starting with the state when capture begins. Iterate it once.
    public nonisolated let states: AsyncStream<State>
    private let stateContinuation: AsyncStream<State>.Continuation

    public nonisolated var imageAspectRatio: Double? { aspectRatio.value }
    private nonisolated let aspectRatio: AspectRatioBox

    // nonisolated(unsafe): AVCaptureSession is not marked Sendable, but a preview layer has to be
    // attached on the main thread. Only this actor configures and runs the session; the main
    // thread merely hands the reference to AVCaptureVideoPreviewLayer, which supports that.
    private nonisolated(unsafe) let session = AVCaptureSession()
    private let output = AVCaptureVideoDataOutput()
    private let outputQueue = DispatchQueue(label: "dev.aibol.formcoach.camera.frames", qos: .userInitiated)
    private let outputDelegate: VideoOutputDelegate
    private let pipeline: PoseDetectionPipeline<PoseImage>

    private var input: AVCaptureDeviceInput?
    private var state: State
    private var wantsRunning = false
    private var isConfigured = false
    /// Portrait, until the preview reports the real angle.
    private var rotationAngle: CGFloat = 90
    private var observers: [any NSObjectProtocol] = []

    public init(position: Position = .front) {
        // Only the newest pose matters for live feedback; drop stale ones.
        let (stream, continuation) = AsyncStream.makeStream(of: PoseFrame.self, bufferingPolicy: .bufferingNewest(1))
        let (states, stateContinuation) = AsyncStream.makeStream(of: State.self, bufferingPolicy: .bufferingNewest(1))
        let aspectRatio = AspectRatioBox()
        let pipeline = PoseDetectionPipeline<PoseImage>(
            detector: { try await VisionPoseDetector.detect(in: $0) },
            onResult: { image, pose in
                aspectRatio.value = image.aspectRatio
                continuation.yield(pose ?? PoseFrame(timestamp: image.timestamp, joints: [:]))
            }
        )
        self.frames = stream
        self.continuation = continuation
        self.states = states
        self.stateContinuation = stateContinuation
        self.aspectRatio = aspectRatio
        self.pipeline = pipeline
        self.outputDelegate = VideoOutputDelegate(pipeline: pipeline)
        self.state = State(position: position)
    }

    isolated deinit {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        continuation.finish()
        stateContinuation.finish()
    }

    // MARK: - PoseProvider

    /// Asks for camera access if needed and starts capture.
    /// Throws `cameraUnavailable` without prompting when the device has no camera.
    public func start() async throws {
        guard !wantsRunning else { return }
        guard Self.device(for: state.position) != nil else { throw PoseProviderError.cameraUnavailable }
        wantsRunning = true
        do {
            try await Self.requireCameraAccess()
            // `stop()` may have been called while the permission alert was on screen.
            guard wantsRunning else { return }
            try configureIfNeeded()
        } catch {
            wantsRunning = false
            throw error
        }
        observeSystemEvents()
        updateThermalPolicy()
        session.startRunning()
        publishState()
    }

    public func stop() async {
        guard wantsRunning else { return }
        wantsRunning = false
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers.removeAll()
        if session.isRunning { session.stopRunning() }
        state.interruption = nil
    }

    // MARK: - Camera control

    /// Switches between the front and the back camera; works while running.
    /// If the other camera cannot be used, the current one stays active and an error is thrown.
    public func setPosition(_ position: Position) throws {
        guard position != state.position else { return }
        if isConfigured {
            session.beginConfiguration()
            defer { session.commitConfiguration() }
            try installInput(for: position)
        } else if Self.device(for: position) == nil {
            throw PoseProviderError.cameraUnavailable
        }
        state.position = position
        publishState()
    }

    /// Sets the clockwise angle, in degrees, that makes the camera image upright on screen: the
    /// `videoRotationAngleForHorizonLevelPreview` of an `AVCaptureDevice.RotationCoordinator`.
    public func setVideoRotationAngle(_ angle: Double) {
        rotationAngle = CGFloat(angle)
        configureOutputConnection()
    }

    /// Shows this camera in `layer`.
    @MainActor
    public func connectPreview(_ layer: AVCaptureVideoPreviewLayer) {
        layer.session = session
    }

    /// The camera used for `position`, or `nil` if the device has none (e.g. the simulator).
    public nonisolated static func device(for position: Position) -> AVCaptureDevice? {
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position.avPosition)
    }

    // MARK: - Configuration

    private static func requireCameraAccess() async throws {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            return
        case .notDetermined:
            guard await AVCaptureDevice.requestAccess(for: .video) else {
                throw PoseProviderError.cameraAccessDenied
            }
        case .denied, .restricted:
            throw PoseProviderError.cameraAccessDenied
        @unknown default:
            throw PoseProviderError.cameraAccessDenied
        }
    }

    private func configureIfNeeded() throws {
        guard !isConfigured else { return }
        session.beginConfiguration()
        defer { session.commitConfiguration() }

        // 720p is more than the pose model needs and keeps the device cooler.
        if session.canSetSessionPreset(.hd1280x720) { session.sessionPreset = .hd1280x720 }

        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        ]
        output.setSampleBufferDelegate(outputDelegate, queue: outputQueue)
        if !session.outputs.contains(output) {
            guard session.canAddOutput(output) else { throw PoseProviderError.cameraUnavailable }
            session.addOutput(output)
        }
        try installInput(for: state.position)
        isConfigured = true
    }

    /// Replaces the camera input. Must be called between `beginConfiguration` and `commitConfiguration`.
    private func installInput(for position: Position) throws {
        guard let device = Self.device(for: position),
              let newInput = try? AVCaptureDeviceInput(device: device)
        else { throw PoseProviderError.cameraUnavailable }

        let previous = input
        if let previous { session.removeInput(previous) }
        guard session.canAddInput(newInput) else {
            if let previous, session.canAddInput(previous) {
                session.addInput(previous)
                configureOutputConnection()
            }
            throw PoseProviderError.cameraUnavailable
        }
        session.addInput(newInput)
        input = newInput
        configureOutputConnection()
    }

    /// Buffers are rotated upright by the capture pipeline, and never mirrored: detection on the
    /// real image keeps left and right joints correct, and the pose is mirrored afterwards.
    private func configureOutputConnection() {
        guard let connection = output.connection(with: .video) else { return }
        if connection.isVideoRotationAngleSupported(rotationAngle) {
            connection.videoRotationAngle = rotationAngle
        }
        if connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = false
        }
    }

    // MARK: - Interruptions and heat

    private func observeSystemEvents() {
        guard observers.isEmpty else { return }
        observe(AVCaptureSession.runtimeErrorNotification, object: session) { provider, _ in
            provider.restartAfterRuntimeError()
        }
        observe(ProcessInfo.thermalStateDidChangeNotification, object: nil) { provider, _ in
            provider.updateThermalPolicy()
        }
        #if os(iOS)
        observe(AVCaptureSession.wasInterruptedNotification, object: session) { provider, reason in
            provider.interruptionBegan(reason: reason)
        }
        // The system restarts the session by itself when the interruption is over.
        observe(AVCaptureSession.interruptionEndedNotification, object: session) { provider, _ in
            provider.interruptionEnded()
        }
        #endif
    }

    /// Calls `handler` on this actor with the notification's interruption reason, if it has one.
    private func observe(
        _ name: Notification.Name,
        object: AnyObject?,
        handler: @escaping @Sendable (isolated CameraPoseProvider, Int?) -> Void
    ) {
        observers.append(NotificationCenter.default.addObserver(forName: name, object: object, queue: nil) { [weak self] note in
            #if os(iOS)
            let reason = note.userInfo?[AVCaptureSessionInterruptionReasonKey] as? Int
            #else
            let reason: Int? = nil
            #endif
            guard let self else { return }
            Task { await handler(self, reason) }
        })
    }

    private func restartAfterRuntimeError() {
        guard wantsRunning, !session.isRunning else { return }
        session.startRunning()
    }

    private func updateThermalPolicy() {
        let interval = DetectionGate.minimumInterval(for: ProcessInfo.processInfo.thermalState)
        pipeline.setMinimumInterval(interval)
        guard state.isThrottled != (interval > 0) else { return }
        state.isThrottled = interval > 0
        publishState()
    }

    #if os(iOS)
    private func interruptionBegan(reason: Int?) {
        state.interruption = switch reason.flatMap(AVCaptureSession.InterruptionReason.init(rawValue:)) {
        case .videoDeviceInUseByAnotherClient, .videoDeviceNotAvailableWithMultipleForegroundApps:
            .inUseByAnotherApp
        case .videoDeviceNotAvailableDueToSystemPressure:
            .overheated
        default:
            .other
        }
        publishState()
    }

    private func interruptionEnded() {
        state.interruption = nil
        publishState()
    }
    #endif

    private func publishState() {
        guard wantsRunning else { return }
        stateContinuation.yield(state)
    }
}

/// Receives camera images on the output queue and feeds the detection pipeline.
private final class VideoOutputDelegate: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, Sendable {
    private let pipeline: PoseDetectionPipeline<PoseImage>
    private let firstTimestamp = Mutex<TimeInterval?>(nil)

    init(pipeline: PoseDetectionPipeline<PoseImage>) {
        self.pipeline = pipeline
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let seconds = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        guard seconds.isFinite else { return }
        // All cameras share the host clock, so time keeps advancing across camera switches.
        let timestamp = firstTimestamp.withLock { first in
            let origin = first ?? seconds
            first = origin
            return seconds - origin
        }
        // Read the position from the connection, not from the provider: right after a switch,
        // images of the previous camera can still be queued.
        let isFront = (connection.inputPorts.first?.input as? AVCaptureDeviceInput)?.device.position == .front
        pipeline.submit(
            PoseImage(
                pixelBuffer: pixelBuffer,
                orientation: .up,
                timestamp: timestamp,
                mirrored: isFront != connection.isVideoMirrored
            ),
            timestamp: timestamp
        )
    }
}
#endif
