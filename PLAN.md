# Fuji RAF Quick Look support for macOS

A two-extension macOS app that gives Finder working thumbnails and spacebar previews for Fujifilm
compressed RAF files, which macOS does not natively support.

## 1. Acceptance criteria

The project is done when all of the following are true on this machine.

1. Selecting a `.RAF` file in Finder and pressing space shows the actual photograph in the Quick Look
panel, at a usable size, right side up.
2. Finder shows a real image thumbnail for `.RAF` files instead of the generic document icon, in icon
view, list view, column view and gallery view.
3. Both behaviours survive a reboot and a Finder relaunch.
4. `qlmanage -t -s 512 -o /tmp ~/Downloads/DSCF4435.RAF` writes a PNG that shows the photograph.
5. It works for lossless-compressed and lossy-compressed RAF, not only uncompressed RAF.

## 2. Non-goals

These are deliberately out of scope, and one of them is a hard platform limit rather than a choice.

- **Double-clicking a RAF to open it in Preview.app will still not work.** Preview.app decodes through
ImageIO / `CGImageSource` and macOS exposes no plugin point for adding an image codec. This is a
platform limitation, not a gap in this project - no third-party app can add codecs to Preview.app.
Quick Look, thumbnails, Finder column and gallery view, and Spotlight are extensible. Preview.app is not.
- No full-resolution X-Trans RAW decode. See section 4 for why the embedded JPEG is the right call.
- No other camera brands. The parser is Fuji RAF only.
- No editing, conversion, export or metadata UI.
- No Mac App Store distribution. This is a locally signed build for personal use.

## 3. Verified diagnosis

This was measured on the real file, not assumed. It matters because it rules out the obvious wrong fix.

The test file is `~/Downloads/DSCF4435.RAF`, 47,862,944 bytes, camera string `X-H2` in the header.

**The camera is already supported by Apple.** macOS 15.7.9 ships a native RAF decoder entry for
`raf.fuji.x-h2`, one of 56 Fuji models listed in
`/System/Library/AssetsV2/com_apple_MobileAsset_RawCamera_Camera/com_apple_MobileAsset_RawCamera_Camera.xml`.
So "wait for Apple to add my camera" is not the answer, and neither is a camera-model allowlist.

**ImageIO still cannot decode it.**

```
sips -g pixelWidth -g pixelHeight DSCF4435.RAF   ->  pixelWidth: <nil>, pixelHeight: <nil>
mdls -name kMDItemPixelWidth DSCF4435.RAF        ->  (null)
mdls -name kMDItemContentType DSCF4435.RAF       ->  "com.fuji.raw-image"
qlmanage -t -s 512 -o <dir> DSCF4435.RAF         ->  no output file produced
```

The type is recognised. The pixels are not.

**The cause is RAW compression.** The file's CFA payload is 42,105,504 bytes against roughly
71,580,096 bytes for packed 14-bit data at its 7872 x 5196 raw dimensions, a ratio of about 59 percent.
That is a compressed RAF. Apple's decoder reads uncompressed RAF only, so a camera set to "compressed"
or "lossless compressed" produces files Finder cannot render even on a listed body.

**Therefore the fix has nothing to do with camera models and everything to do with not depending on
Apple's RAF decoder at all.**

## 4. Design decision: read the embedded JPEG, never the CFA

In a compressed RAF **only the CFA block is compressed**. The metadata and the embedded JPEG preview are
stored verbatim, exactly as in an uncompressed RAF.

Confirmed by extraction from the test file:

```
header offset 84 -> JPEG offset = 148
header offset 88 -> JPEG length = 5,734,342
extracted bytes  -> valid JPEG, SOI ff d8, 4416 x 2944 (13 MP)
```

13 MP is far more than any Quick Look panel or Finder thumbnail can display, and more than a Retina
display shows at full screen.

Consequences of this choice, which is the core of the whole design:

- No demosaicing, no X-Trans handling, no colour science.
- No libraw, no dcraw, no LGPL or CDDL dependency, nothing to vendor or track.
- Preview generation is a seek plus a read of about 6 MB, not a decode of a 47 MB file.
- It works for lossy-compressed RAF too, which libraw does not support.
- It stays working when Fuji ships a new sensor, because the header layout has been stable since
format version `0201`.

The tradeoff accepted: previews are 13 MP rather than the sensor's 40 MP. For Quick Look and thumbnails
that difference is invisible. Full-resolution rendering would require libraw and buys nothing for this
acceptance criteria, so it is deferred, not designed around.

## 5. Verified RAF header layout

Big-endian throughout. Confirmed byte-for-byte against the X-H2 test file.

| Offset | Size | Field | Value in test file |
|---|---|---|---|
| 0 | 16 | Magic `FUJIFILMCCD-RAW ` | matches |
| 16 | 4 | Format version | `0201` |
| 20 | 8 | Camera ID | `FF179501` |
| 28 | 32 | Camera string, null padded | `X-H2` |
| 60 | 4 | Directory version | `0520` |
| 64 | 20 | Unknown | zeros |
| **84** | **4** | **JPEG offset** | **148** |
| **88** | **4** | **JPEG length** | **5,734,342** |
| 92 | 4 | CFA header offset | 0x0057810c |
| 96 | 4 | CFA header length | 0x000056f4 |
| 100 | 4 | CFA offset | 0x0057d800 |
| 104 | 4 | CFA length | 0x02827ca0 |

Only offsets 84 and 88 are needed. The CFA fields are listed for completeness and as a sanity check:
`CFA offset + CFA length` should land at or near the file size.

## 5a. How Finder styles the icon, and why a drawing bug looks like a platform limitation

Worth understanding before debugging any thumbnail, because it misleads convincingly.

Finder does not display your bitmap directly. It calls QuickLookThumbnailing with `iconMode = YES`,
documented in `QLThumbnailGenerationRequest.h` as: *"this will generate something appropriate for
display as a file icon, meaning that the thumbnail might be embedded in a frame, show a curled corner,
draw a background and/or a drop shadow, as appropriate for the platform."* The styling applied is
chosen from the file's content type.

For image types the style is a white photo mat with a drop shadow, with the content filling the mat.
A plain `.jpg` gets exactly that, and so does a `.RAF` once the extension returns a correctly drawn
bitmap - the styling is identical, because the icon style follows the content type, not whether the
pixels came from ImageIO or from a third-party extension.

The trap: if your thumbnail bitmap is mostly empty (see the points-versus-pixels gotcha in section 10),
the mat frames the empty canvas and the photo appears as a small badge in one corner. That looks
convincingly like Apple deliberately withholding full-bleed icons from third-party types, and it is
easy to "confirm" that theory by comparing against a native `.jpg`. It is just a drawing bug.

To inspect the two layers separately, drive the framework directly rather than reading Finder:

```swift
let req = QLThumbnailGenerator.Request(
    fileAt: url, size: CGSize(width: 256, height: 256), scale: 2.0,
    representationTypes: .thumbnail)
req.iconMode = false   // raw, undecorated: this is your extension's actual output
QLThumbnailGenerator.shared.generateBestRepresentation(for: req) { rep, _ in ... }
```

With `iconMode = false` the result should be the photo's own aspect ratio at
`maximumSize * scale` (e.g. 512x342) and completely filled. A square result, or one with transparent
margins, means the bug is yours. Setting `iconMode = true` then shows what Finder will actually draw.
Note that `NSWorkspace.icon(forFile:)` is *not* useful here: it returns the static registered type icon
(a generic page with an extension label) and never invokes Quick Look at all.

## 6. Environment

Confirmed present.

- macOS 15.7.9, build 24G830, Sequoia.
- Intel Mac, x86_64, Core i7-8569U.
- Xcode 26.3, Swift 6.2.4.
- Signing identity available: `Apple Development: `.
- Test file at `~/Downloads/DSCF4435.RAF`.

Note that macOS 15 Sequoia removed support for legacy `.qlgenerator` plugins entirely. Any tutorial
describing that approach is obsolete and will not work here. The only viable API is app extensions.

Deployment target: macOS 13.0. `QLPreviewProvider` requires macOS 12 or later.

## 7. Project layout

One Xcode project, one container app, two extensions, one shared source file.

```
RAFQuickLook.xcodeproj
Shared/
  RAFReader.swift              # the whole format parser, shared by both extensions
RAFQuickLook/                  # container app, exists only to host and register the extensions
  RAFQuickLookApp.swift
  ContentView.swift
  RAFQuickLook.entitlements
RAFThumbnail/                  # thumbnail extension
  ThumbnailProvider.swift
  Info.plist
  RAFThumbnail.entitlements
RAFPreview/                    # preview extension
  PreviewProvider.swift
  Info.plist
  RAFPreview.entitlements
```

`Shared/RAFReader.swift` is added to **both** extension targets via target membership. It is the single
owner of RAF byte-layout knowledge. Neither extension parses anything itself.

Bundle identifiers:

- App: `com.pavlo.RAFQuickLook`
- Thumbnail: `com.pavlo.RAFQuickLook.Thumbnail`
- Preview: `com.pavlo.RAFQuickLook.Preview`

## 8. Step 0: de-risk before writing any real code

**Do this first. It is the only step that can invalidate the project.**

The open risk is extension priority. macOS already declares `com.fuji.raw-image` and its own image
handler already claims that type, then fails to decode it. It is not documented whether a third-party
extension is consulted for a type the system claims. Apple's own docs do not state the precedence rule,
and community reporting is mixed, with legacy system qlgenerators historically winning some types.

This turned out to be a non-issue in practice (see STATUS.md), but prove it in your own build before
investing in the parser rather than assuming.

The spike:

1. Create the Xcode project and add a Quick Look Thumbnail Extension target.
2. Make `provideThumbnail` ignore the file entirely and fill the context with solid red.
3. Declare `com.fuji.raw-image` in `QLSupportedContentTypes`.
4. Build, install to `/Applications`, launch the app once, reset caches, relaunch Finder.
5. Look at a RAF in Finder.

If the thumbnail is red, precedence is fine and the rest of the project is mechanical. If it stays the
generic icon, stop and work the fallback in section 13 before going further.

Do the same one-line spike for the preview extension, returning a red PNG, before writing
`PreviewProvider` properly.

## 9. Step 1: the shared parser

`Shared/RAFReader.swift`. This is the only code that knows the file format.

```swift
import Foundation

/// Reads the uncompressed JPEG preview that every Fujifilm RAF embeds.
///
/// The compressed X-Trans CFA payload is deliberately never touched: in a lossless or lossy RAF only
/// the CFA block is compressed, while the embedded JPEG is stored verbatim. That makes preview
/// generation a seek and a read, with no demosaicing and no third-party RAW library.
enum RAFReader {

    /// RAF files are big-endian and begin with this 16-byte signature.
    private static let signature = Data("FUJIFILMCCD-RAW ".utf8)

    /// Byte offsets of the two header fields we need, verified against a real X-H2 file.
    private static let jpegOffsetField = 84
    private static let jpegLengthField = 88
    private static let headerSize = 128

    enum Failure: Error {
        case notARAF
        case malformedHeader
        case truncated
        case notAJPEG
    }

    /// Returns the bytes of the embedded JPEG preview for `url`.
    static func embeddedJPEG(at url: URL) throws -> Data {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        guard let header = try handle.read(upToCount: headerSize),
              header.count == headerSize
        else { throw Failure.truncated }

        guard header.starts(with: signature) else { throw Failure.notARAF }

        guard let offset = header.bigEndianUInt32(at: jpegOffsetField),
              let length = header.bigEndianUInt32(at: jpegLengthField),
              length > 0
        else { throw Failure.malformedHeader }

        // Never trust header arithmetic against a corrupt or hostile file.
        let fileSize = try handle.seekToEnd()
        guard UInt64(offset) + UInt64(length) <= fileSize else { throw Failure.malformedHeader }

        try handle.seek(toOffset: UInt64(offset))
        guard let jpeg = try handle.read(upToCount: Int(length)),
              jpeg.count == Int(length)
        else { throw Failure.truncated }

        guard jpeg.starts(with: [0xFF, 0xD8]) else { throw Failure.notAJPEG }
        return jpeg
    }
}

private extension Data {
    /// Reads a big-endian UInt32 at a byte offset relative to the start of this Data.
    func bigEndianUInt32(at offset: Int) -> UInt32? {
        guard offset >= 0, offset + 4 <= count else { return nil }
        let base = startIndex + offset
        return self[base ..< base + 4].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
    }
}
```

Two things worth keeping as written.

`FileHandle` rather than `Data(contentsOf:)`, because reading 6 MB out of a 47 MB file matters when
Finder scrolls a directory of hundreds of frames.

The bounds check against real file size, because the offsets come from the file itself and a truncated
download would otherwise produce an out-of-range read inside a system extension process.

## 10. Step 2: the thumbnail extension

Target type: Quick Look Thumbnail Extension. `RAFThumbnail/ThumbnailProvider.swift`.

```swift
import ImageIO
import QuickLookThumbnailing

final class ThumbnailProvider: QLThumbnailProvider {

    override func provideThumbnail(
        for request: QLFileThumbnailRequest,
        _ handler: @escaping (QLThumbnailReply?, Error?) -> Void
    ) {
        do {
            let jpeg = try RAFReader.embeddedJPEG(at: request.fileURL)

            // Let ImageIO downsample and apply EXIF orientation, so we never decode the full
            // 13 MP preview just to draw a 512 px icon.
            let maxPixel = Int(max(request.maximumSize.width, request.maximumSize.height) * request.scale)

            guard let source = CGImageSourceCreateWithData(jpeg as CFData, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                      kCGImageSourceCreateThumbnailFromImageAlways: true,
                      kCGImageSourceCreateThumbnailWithTransform: true,
                      kCGImageSourceThumbnailMaxPixelSize: maxPixel,
                  ] as CFDictionary)
            else { throw RAFReader.Failure.notAJPEG }

            // contextSize is in points, and per QLThumbnailReply's contract one of its dimensions
            // should match request.maximumSize. Giving it the image's aspect ratio means no padding
            // is baked into the bitmap.
            let box = Self.aspectFit(
                CGSize(width: image.width, height: image.height),
                into: request.maximumSize
            )

            handler(QLThumbnailReply(contextSize: box) { context in
                // The context is sized in PIXELS (contextSize * request.scale) with an identity
                // transform, so draw against its own pixel dimensions. Using the point-based
                // contextSize here draws at 1/scale size in a corner of the bitmap.
                context.draw(image, in: CGRect(
                    x: 0, y: 0,
                    width: CGFloat(context.width),
                    height: CGFloat(context.height)
                ))
                return true
            }, nil)
        } catch {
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
```

`RAFThumbnail/Info.plist`:

```xml
<key>NSExtension</key>
<dict>
    <key>NSExtensionAttributes</key>
    <dict>
        <key>QLSupportedContentTypes</key>
        <array>
            <string>com.fuji.raw-image</string>
        </array>
        <key>QLThumbnailMinimumDimension</key>
        <integer>0</integer>
    </dict>
    <key>NSExtensionPointIdentifier</key>
    <string>com.apple.quicklook.thumbnail</string>
    <key>NSExtensionPrincipalClass</key>
    <string>$(PRODUCT_MODULE_NAME).ThumbnailProvider</string>
</dict>
```

The UTI string must be exactly `com.fuji.raw-image`, which is what `mdls` reported for the test file.
Quick Look matches on exact UTI, so a near miss silently does nothing.

**The gotcha that actually bit, and cost the most time.** `QLThumbnailReply(contextSize:)` takes a size
in **points**, but the `CGContext` handed to the drawing block is the **pixel** bitmap
(`contextSize * request.scale`) with an identity transform. Drawing into a point-sized rect therefore
paints at `1/scale` size in the bottom-left corner of the bitmap, leaving the rest transparent.

That failure is deceptive, because Finder then applies its icon styling (see section 5a) to your
mostly-empty bitmap: you get a photo mat framing a small image in the corner, which looks exactly like
"macOS refuses to give third-party types a real thumbnail" rather than like an arithmetic bug. Always
draw against `context.width` / `context.height`.

Orientation is handled by `kCGImageSourceCreateThumbnailWithTransform`, so no CTM flip is needed. If a
thumbnail ever does render upside down, flip the CTM rather than pre-transforming the image.

## 11. Step 3: the preview extension

Target type: Quick Look Preview Extension, configured as a **data-based** preview. This is the simpler
and better path for an image: return JPEG bytes and let Quick Look render them, rather than building and
laying out an `NSView` hierarchy.

`RAFPreview/PreviewProvider.swift`:

```swift
import ImageIO
import QuickLook
import UniformTypeIdentifiers

// The QLPreviewingController conformance is load-bearing and must be declared explicitly:
// QLPreviewProvider does NOT itself conform to it (its header only says subclasses "should"), and
// the protocol's methods are all @optional, so nothing in the type system will tell you it is
// missing. The file-request method is completion-handler based, not async/throws.
final class PreviewProvider: QLPreviewProvider, QLPreviewingController {

    func providePreview(
        for request: QLFilePreviewRequest,
        completionHandler handler: @escaping (QLPreviewReply?, Error?) -> Void
    ) {
        do {
            let jpeg = try RAFReader.embeddedJPEG(at: request.fileURL)
            let size = Self.pixelSize(of: jpeg) ?? CGSize(width: 1024, height: 768)

            // Hand Quick Look the JPEG verbatim. It already knows how to display one.
            handler(QLPreviewReply(dataOfContentType: .jpeg, contentSize: size) { _ in jpeg }, nil)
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
```

`RAFPreview/Info.plist`:

```xml
<key>NSExtension</key>
<dict>
    <key>NSExtensionAttributes</key>
    <dict>
        <key>QLSupportedContentTypes</key>
        <array>
            <string>com.fuji.raw-image</string>
        </array>
        <key>QLIsDataBasedPreview</key>
        <true/>
    </dict>
    <key>NSExtensionPointIdentifier</key>
    <string>com.apple.quicklook.preview</string>
    <key>NSExtensionPrincipalClass</key>
    <string>$(PRODUCT_MODULE_NAME).PreviewProvider</string>
</dict>
```

`QLIsDataBasedPreview` selects the data-based path and makes `QLPreviewProvider` the right base class.
**It belongs inside `NSExtensionAttributes`**, as written above. This was verified the hard way: moving
it up to the `NSExtension` level makes the system fall back to the view-based flow and assert inside
`QLPreviewExtensionViewController`, with no useful message (`*** Assertion failure in <private>,
QLPreviewExtensionViewController.m:139`), because there is no view controller to instantiate.

Both preview-side failure modes are silent in the UI and only visible in the log, so watch it while
testing (section 13):

| Symptom in the log | Cause |
|---|---|
| `The principal object does not implement the QLPreviewingController protocol or is not a subclass of either NSViewController or QLPreviewProvider` | missing `QLPreviewingController` conformance, or a method signature that does not match the protocol |
| `Assertion failure in ... QLPreviewExtensionViewController.m` | `QLIsDataBasedPreview` missing or in the wrong dictionary |

In both cases Quick Look silently falls back to a generic metadata card showing the file icon, name and
size. That card is easy to mistake for "the preview extension worked" - it does not mean your code ran.

## 12. Step 4: container app, entitlements, install

The container app has no real function. It exists because extensions cannot be installed on their own,
and because launching it once is what registers them with PluginKit.

Make it a single SwiftUI window that states what is installed and how to test it. Keep it to a few lines.
Do not build a settings UI, a format list, or a preferences pane. Nothing in the acceptance criteria
needs one.

Entitlements, identical for both extensions:

```xml
<key>com.apple.security.app-sandbox</key>
<true/>
<key>com.apple.security.files.user-selected.read-only</key>
<true/>
```

Keep the sandbox on. If reads fail inside the extension, that is the first thing to test, but do not
start by disabling it.

Install sequence, which matters and is easy to get wrong:

```sh
# 1. Build Release.
xcodebuild -project RAFQuickLook.xcodeproj -scheme RAFQuickLook -configuration Release build

# 2. Copy to /Applications. Extensions registered from a build directory are unreliable.
cp -R build/Release/RAFQuickLook.app /Applications/

# 3. Launch once so PluginKit registers both extensions.
open /Applications/RAFQuickLook.app

# 4. Confirm registration.
pluginkit -mAvvv -p com.apple.quicklook.thumbnail | grep -i rafquicklook
pluginkit -mAvvv -p com.apple.quicklook.preview   | grep -i rafquicklook

# 5. Clear caches and restart Finder.
qlmanage -r
qlmanage -r cache
killall Finder
```

Both extensions should also appear under System Settings, General, Login Items and Extensions, Quick Look.
If they appear but are switched off, switch them on.

## 13. Step 5: verification

Work these in order. Stop at the first failure and fix it before continuing.

**Headless thumbnail check**, the fastest signal and the one that does not involve Finder caching:

```sh
qlmanage -t -s 512 -o /tmp ~/Downloads/DSCF4435.RAF
open /tmp/DSCF4435.RAF.png
```

**Parser check in isolation.** Before blaming the extension, confirm the parser agrees with the numbers
in section 5 for the test file: offset 148, length 5,734,342, result 4416 x 2944.

**Finder thumbnail check.** Open `~/Downloads` in icon view. Toggle to list, column and gallery view.
Note that `qlmanage -r cache` plus `killall Finder` is needed after each rebuild, and a reboot is
sometimes needed when previews get stuck.

**Spacebar check.** Select the RAF, press space, confirm the photograph appears right side up at panel
size.

**Persistence check.** Reboot and repeat the Finder and spacebar checks.

**Compression coverage check.** Shoot or obtain one uncompressed, one lossless-compressed and one
lossy-compressed RAF, and confirm all three preview. This is the check that proves the embedded-JPEG
design was the right call.

Debugging, since Xcode's debugger is close to useless against a system-launched extension:

```sh
# Watch Quick Look and both extensions live.
log stream --style compact --predicate \
  'subsystem BEGINSWITH "com.apple.quicklook" OR process CONTAINS "RAFThumbnail" OR process CONTAINS "RAFPreview"'
```

Use `NSLog` inside the providers. `print` will not reach the log.

## 14. Risks and mitigations

Reordered after implementation, by what actually caused trouble.

**Silent API-contract mistakes. The real risk, and both of them bit.** Neither the compiler nor the UI
tells you anything useful:

1. `QLPreviewProvider` does not conform to `QLPreviewingController`, and that protocol's methods are
all `@optional`. A subclass with a plausible-looking `providePreview(for:) async throws -> QLPreviewReply`
compiles cleanly, is never called, and Quick Look falls back to a generic metadata card. The correct
method is `providePreview(for:completionHandler:)`, and the conformance must be declared. See section 11.
2. `QLThumbnailReply(contextSize:)` is in points; the `CGContext` is in pixels. See section 10.

Mitigation: read the SDK headers directly rather than trusting documentation, memory, or third-party
sample code. They are the authority and they are on disk:
`/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk/System/Library/Frameworks/{QuickLookUI,QuickLookThumbnailing}.framework/Versions/A/Headers/`.
Also watch the log while testing; both failures are invisible in the UI but explicit in the log.

**Mistaking Finder's icon styling for a platform limitation.** Cost more time than the bugs themselves.
See section 5a, and always check `iconMode = false` output before concluding anything about what macOS
"allows".

**Extension priority against a system-claimed UTI.** Assumed to be the main risk when this plan was
written; turned out to be a non-issue. Both extensions were consulted for `com.fuji.raw-image` without
any special handling. No other installed extension claims that type, and Apple's own decoder failing on
compressed RAF does not prevent ours from being called. The step 0 spike is still worth doing, since it
is cheap and eliminates this question in an hour.

**Finder cache staleness masking a working build.** Real and persistent. Between builds:
`qlmanage -r && qlmanage -r cache && killall Finder`, kill the running appex processes, and test with a
*freshly copied* file (a new inode), since icon caching survives more than expected. Prefer driving
`QLThumbnailGenerator` directly (section 5a) over reading Finder, which removes caching from the picture
entirely. Note `qlmanage -t` hangs indefinitely on this machine for RAF files, so do not rely on it;
`qlmanage -p` works and opens a window that blocks until closed.

## 15. Deferred

Not now, and none of it is needed for the acceptance criteria.

- Full-resolution rendering via libraw, if 13 MP previews ever prove insufficient. Note libraw supports
lossless but not lossy RAF compression, so the embedded-JPEG path would have to stay as the fallback.
- Other camera brands.
- A Spotlight importer for RAF metadata, which is a separate `mdimporter` and a separate project.
- Notarization and distribution.

## 16. References

Format:

- Fujifilm RAF layout, libopenraw: https://libopenraw.freedesktop.org/formats/raf/
- Fujifilm RAF, file format wiki: http://justsolve.archiveteam.org/wiki/Fujifilm_RAF
- How Fuji lossless compression works: https://capnfabs.net/posts/fuji-raf-compression-algorithm/
- LibRaw compressed RAF support, for the deferred path: https://www.libraw.org/news/libraw-compressed-fujifilm-raf-support

Apple APIs:

- QLPreviewProvider: https://developer.apple.com/documentation/quicklookui/qlpreviewprovider
- QLPreviewReply: https://developer.apple.com/documentation/quicklookui/qlpreviewreply
- QLThumbnailProvider: https://developer.apple.com/documentation/quicklookthumbnailing/qlthumbnailprovider

Platform behaviour:

- Sequoia dropped qlgenerator plugins: https://eclecticlight.co/2024/10/31/how-sequoia-has-changed-quicklook-and-its-thumbnails/
- How Quick Look creates thumbnails and previews: https://eclecticlight.co/2024/11/04/how-does-quicklook-create-thumbnails-and-previews-with-an-update-to-mints/
- Thumbnail extension walkthrough: https://blog.smittytone.net/2019/11/18/how-to-provide-file-icon-thumbnails-in-macos-catalina/

Prior art:

- JXLook, an open-source Quick Look extension for a third-party image format, the closest structural
analogue to this project: https://github.com/yllan/JXLook
