import ImageIO
import os.log
import QuickLookThumbnailing

private let log = Logger(subsystem: "com.pavlo.RAFQuickLook.Thumbnail", category: "diagnostics")

final class ThumbnailProvider: QLThumbnailProvider {

    override func provideThumbnail(
        for request: QLFileThumbnailRequest,
        _ handler: @escaping (QLThumbnailReply?, Error?) -> Void
    ) {
        do {
            let jpeg = try RAFReader.embeddedJPEG(at: request.fileURL)

            // Let ImageIO downsample and apply EXIF orientation, so we never decode the full
            // 13 MP preview just to draw a small icon.
            let maxPixel = Int(max(request.maximumSize.width, request.maximumSize.height) * request.scale)

            guard let source = CGImageSourceCreateWithData(jpeg as CFData, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                      kCGImageSourceCreateThumbnailFromImageAlways: true,
                      kCGImageSourceCreateThumbnailWithTransform: true,
                      kCGImageSourceThumbnailMaxPixelSize: maxPixel,
                  ] as CFDictionary)
            else { throw RAFReader.Failure.notAJPEG }

            // contextSize is in points, and per QLThumbnailReply's contract one of its dimensions
            // should match request.maximumSize. Giving it the image's aspect ratio means the
            // thumbnail is exactly the shape of the photo, with no padding baked into the bitmap -
            // Quick Look's icon styling adds the photo mat and shadow around it, the same way it
            // does for a natively decoded JPEG.
            let box = Self.aspectFit(
                CGSize(width: image.width, height: image.height),
                into: request.maximumSize
            )

            handler(QLThumbnailReply(contextSize: box) { context in
                // The context is sized in PIXELS (contextSize * request.scale) with an identity
                // transform, so draw against its own pixel dimensions. Using the point-based
                // contextSize here would draw at 1/scale size in a corner of the bitmap.
                context.draw(image, in: CGRect(
                    x: 0, y: 0,
                    width: CGFloat(context.width),
                    height: CGFloat(context.height)
                ))
                return true
            }, nil)
        } catch {
            log.error("thumbnail failed for \(request.fileURL.lastPathComponent, privacy: .public): \(String(describing: error), privacy: .public)")
            handler(nil, error)
        }
    }

    /// Scales `size` down to fit inside `box`, preserving aspect ratio.
    private static func aspectFit(_ size: CGSize, into box: CGSize) -> CGSize {
        guard size.width > 0, size.height > 0 else { return box }
        let scale = min(box.width / size.width, box.height / size.height)
        return CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
    }
}
