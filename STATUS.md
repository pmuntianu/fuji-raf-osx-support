Both acceptance criteria are met. See PLAN.md for the design; this file records what was verified and
what the real bugs turned out to be.

## Working

`/Applications/RAFQuickLook.app`, built from this project with `xcodegen generate` then
`xcodebuild -project RAFQuickLook.xcodeproj -scheme RAFQuickLook -configuration Release`.
Both extensions are embedded, signed with the local `Apple Development` identity, and registered.

**Spacebar Quick Look.** Verified by hand on `~/Downloads/DSCF4435.RAF` (X-H2, lossless-compressed):
pressing space shows the photograph full-bleed, filling the preview window, correctly oriented, with no
metadata sidebar. Confirmed in the log as a clean run with no assertion.

**Finder thumbnails.** Verified against a freshly copied file after a full cache reset, in the same
folder as a `.jpg` and a `.tiff` of the same image for direct comparison. All three are
indistinguishable: same photo mat, same drop shadow, same full-bleed content, same aspect ratio.
Also verified at the framework level: `iconMode = false` yields 512x342 for the RAF versus 512x341 for
the JPEG, i.e. the photo's own aspect ratio, fully filled.

## The two real bugs

Both were silent API-contract mistakes. Neither produced a compiler error or a useful UI symptom, and
both are now written up in PLAN.md (sections 10, 11 and 14) so they are not repeated.

**1. Preview extension was never invoked.** `PreviewProvider` subclassed `QLPreviewProvider` and
implemented `providePreview(for:) async throws -> QLPreviewReply`. That is not the protocol method.
`QLPreviewProvider` does not itself conform to `QLPreviewingController` (its header only says subclasses
"should"), and that protocol's methods are all `@optional`, so nothing flagged the mismatch. The real
method is the completion-handler based `providePreview(for:completionHandler:)`. Fixed by declaring the
conformance and matching the signature.

A related trap: `QLIsDataBasedPreview` must be inside `NSExtensionAttributes`. Moving it to the
`NSExtension` level makes the system take the view-based path and assert inside
`QLPreviewExtensionViewController` instead.

**2. Thumbnails were drawn at 1/scale in a corner.** `QLThumbnailReply(contextSize:)` takes points, but
the `CGContext` passed to the drawing block is the pixel bitmap (`contextSize * request.scale`) with an
identity transform. Drawing into a point-sized rect painted the image at half size in the bottom-left
of a 512x512 canvas, leaving the rest transparent. Fixed by drawing against `context.width` /
`context.height`.

## A wrong conclusion worth recording

Bug 2 presented as Finder framing the photo as a small badge in the corner of a white page, while a
`.jpg` beside it rendered full-bleed. I investigated that at length and concluded it was an inherent
platform behaviour - that macOS reserves full-bleed icons for types ImageIO decodes natively and always
frames third-party extension output. I had supporting evidence: a controlled JPEG/TIFF/RAF comparison,
`NSWorkspace.icon(forFile:)` returning a generic page-with-label icon, and JXLook using the same code
shape. That conclusion was wrong.

What it actually was: Finder applies its normal image icon styling (white photo mat plus shadow, chosen
by content type - see PLAN.md section 5a) to whatever bitmap the extension returns. Our bitmap was
mostly empty, so the mat framed empty space. Once the drawing bug was fixed the RAF icon became
pixel-identical to the JPEG.

Two lessons, both now baked into PLAN.md:

- The SDK headers on disk are the authority. Reading `QLPreviewProvider.h`, `QLPreviewingController.h`,
`QLThumbnailReply.h` and `QLThumbnailGenerationRequest.h` would have found both bugs and the icon-mode
explanation immediately. Every wrong theory in this investigation came from reasoning about behaviour
instead of reading the contract.
- Drive `QLThumbnailGenerator` directly with `iconMode = false` to see the extension's own output before
drawing any conclusion from what Finder displays. `NSWorkspace.icon(forFile:)` is a red herring: it
returns the static registered type icon and never invokes Quick Look.

## Not covered

- Double-clicking a RAF still opens nothing useful, by design. Preview.app is not extensible; see
PLAN.md section 2.
- Only tested against one file, an X-H2 lossless-compressed RAF. The uncompressed and lossy-compressed
paths should work identically, since all three store the embedded JPEG the same way, but are untested
(PLAN.md section 13 has the check).
- Not notarized; a locally signed build for personal use.
