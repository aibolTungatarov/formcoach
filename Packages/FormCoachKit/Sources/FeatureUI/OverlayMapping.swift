import CoreGraphics
import FormEngine

/// Maps normalized pose points (top-left origin) to a view that shows the same image.
///
/// With an image aspect ratio the image fills the view and is cropped at the center, like
/// `AVLayerVideoGravity.resizeAspectFill`. Without one the points are stretched over the view.
///
/// There is no mirroring here: for the front camera `CameraPoseProvider` already delivers
/// mirrored poses, which match the mirrored preview as they are.
struct OverlayMapping: Equatable, Sendable {
    /// Where the whole image lies in view coordinates; extends beyond the view where it is cropped.
    let imageRect: CGRect

    /// - Parameter imageAspectRatio: Width / height of the upright image.
    init(imageAspectRatio: Double? = nil, viewSize: CGSize) {
        guard let ratio = imageAspectRatio, ratio.isFinite, ratio > 0,
              viewSize.width > 0, viewSize.height > 0
        else {
            imageRect = CGRect(origin: .zero, size: viewSize)
            return
        }
        // The smallest size with the image's proportions that covers the view.
        let size = CGSize(
            width: max(viewSize.width, viewSize.height * ratio),
            height: max(viewSize.height, viewSize.width / ratio)
        )
        imageRect = CGRect(
            x: (viewSize.width - size.width) / 2,
            y: (viewSize.height - size.height) / 2,
            width: size.width,
            height: size.height
        )
    }

    func viewPoint(_ point: Point2D) -> CGPoint {
        CGPoint(
            x: imageRect.minX + point.x * imageRect.width,
            y: imageRect.minY + point.y * imageRect.height
        )
    }
}
