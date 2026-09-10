import ImageIO
import QuickLookUI
import UniformTypeIdentifiers

// QLPreviewProvider itself declares no preview method - the actual entry point comes from
// QLPreviewingController, which the header docs say a data-based subclass "should conform to."
// That protocol's file-request method is completion-handler based, not async/throws; overriding
// with the wrong shape compiles (nothing enforces it without this conformance) but is silently
// never called, and the system asserts when it tries to dispatch to a method that doesn't exist.
final class PreviewProvider: QLPreviewProvider, QLPreviewingController {

    func providePreview(for request: QLFilePreviewRequest, completionHandler handler: @escaping (QLPreviewReply?, Error?) -> Void) {
        do {
            let jpeg = try RAFReader.embeddedJPEG(at: request.fileURL)
            let size = Self.pixelSize(of: jpeg) ?? CGSize(width: 1024, height: 768)

            // Hand Quick Look the JPEG verbatim. It already knows how to display one.
            let reply = QLPreviewReply(dataOfContentType: .jpeg, contentSize: size) { _ in jpeg }
            handler(reply, nil)
        } catch {
            handler(nil, error)
        }
    }

    private static func pixelSize(of jpeg: Data) -> CGSize? {
        guard let source = CGImageSourceCreateWithData(jpeg as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = props[kCGImagePropertyPixelWidth] as? Int,
              let height = props[kCGImagePropertyPixelHeight] as? Int
        else { return nil }
        return CGSize(width: width, height: height)
    }
}
