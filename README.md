# RAF Quick Look

Adds real Finder thumbnails and a working spacebar Quick Look preview for Fujifilm `.RAF` files, including compressed and lossless-compressed RAW, which macOS does not decode natively.
Select a `.RAF` file in Finder and press space to see the photo.
Finder icon view, list view, column view and gallery view all show a real thumbnail instead of a generic document icon.

## Installation for dummies

No Xcode, no Terminal, no developer account.
Seven steps, most of them clicking.

1. Go to the [Releases page](https://github.com/pmuntianu/fuji-raf-osx-support/releases) and click
`RAFQuickLook.zip` under the newest release to download it.
2. Open your Downloads folder.
Safari usually unzips it automatically; if you still see `RAFQuickLook.zip`, double-click it to get
`RAFQuickLook.app`.
3. Drag `RAFQuickLook.app` into your `Applications` folder.
4. Double-click `RAFQuickLook.app` to open it.
macOS will refuse and say it cannot verify the developer.
That is expected: this build is not signed with a paid Apple Developer account, only self-signed enough
to run at all, and macOS is cautious about anything downloaded from the internet that isn't.
5. Open **System Settings → Privacy & Security**, scroll down to the message about `RAFQuickLook` being
blocked, and click **Open Anyway**.
Confirm **Open Anyway** once more in the popup that follows.
6. A small window appears.
It has nothing useful in it; quit it with **⌘Q**.
Opening it once is only what lets macOS notice the two Quick Look extensions inside it.
7. Restart Finder so it picks the extensions up right away: hold **⌥ (Option)** and right-click the
Finder icon in the Dock, then choose **Relaunch**.
(Restarting your whole Mac works too, if that is easier to remember.)

Select any `.RAF` file in Finder and press space.
You should see the photo.

If step 5 never shows an **Open Anyway** button, that particular block needs the quarantine flag removed
by hand instead.
Open **Terminal** (Applications → Utilities → Terminal), paste this, press return, then try opening the
app again:

```sh
xattr -cr /Applications/RAFQuickLook.app
```

This does not turn off your Mac's security.
It only tells macOS that this one app, which you downloaded and placed in Applications yourself, is fine
to run - the same thing step 5's **Open Anyway** button does, just without the popup.

## Download a pre-built release (command line)

The same release from the command line, useful for scripting an install or if you would rather not
click through System Settings:

```sh
curl -L -o RAFQuickLook.zip \
  https://github.com/pmuntianu/fuji-raf-osx-support/releases/latest/download/RAFQuickLook.zip
ditto -x -k RAFQuickLook.zip .
cp -R RAFQuickLook.app /Applications/

# Same idea as the Terminal fallback above: this build isn't notarized, so a browser-downloaded
# copy gets a quarantine flag that makes Gatekeeper refuse to open it. This clears that flag.
xattr -cr /Applications/RAFQuickLook.app

open /Applications/RAFQuickLook.app
qlmanage -r
qlmanage -r cache
killall Finder
```

## Requirements to build it yourself

- macOS 13 or later.
- Xcode 15 or later (Xcode 26 was used during development).
- [XcodeGen](https://github.com/yonaskolb/XcodeGen), installed with `brew install xcodegen`.

No Apple Developer account is needed.
The project builds with ad-hoc code signing, which is enough for running an app you built yourself on your own Mac.

## Build and install

```sh
git clone https://github.com/pmuntianu/fuji-raf-osx-support.git
cd fuji-raf-osx-support

# Generate the Xcode project from project.yml
xcodegen generate

# Build a release binary
xcodebuild -project RAFQuickLook.xcodeproj -scheme RAFQuickLook -configuration Release -derivedDataPath build build

# Install it
cp -R build/Build/Products/Release/RAFQuickLook.app /Applications/

# Launch it once. This has no window worth looking at; it only exists so
# macOS registers the two Quick Look extensions inside it.
open /Applications/RAFQuickLook.app

# Reset Quick Look's caches so Finder picks up the new extensions immediately,
# instead of whenever it next feels like it
qlmanage -r
qlmanage -r cache
killall Finder
```

Select any `.RAF` file in Finder and press space.
If the thumbnail in Finder does not update right away, that is usually stale icon caching rather than a broken install; try selecting a freshly downloaded or freshly copied `.RAF` file, since Finder caches icons per file rather than per app version.

### If you prefer Xcode's GUI

Open `RAFQuickLook.xcodeproj` after running `xcodegen generate`, select the `RAFQuickLook` scheme, and build (⌘B).
The signing settings default to "Sign to Run Locally," which needs no Apple ID.
If you do have a paid Apple Developer account and want a normal Apple Development signature instead, override it when building from the command line:

```sh
xcodebuild -project RAFQuickLook.xcodeproj -scheme RAFQuickLook -configuration Release \
  CODE_SIGN_IDENTITY="Apple Development" DEVELOPMENT_TEAM=<your team ID> \
  -derivedDataPath build build
```

## Uninstalling

```sh
rm -rf /Applications/RAFQuickLook.app
qlmanage -r
qlmanage -r cache
killall Finder
```

## Cutting a release

Pushing a `v*` tag is what makes [the workflow](.github/workflows/build.yml) attach a build to a GitHub
Release; ordinary pushes to `main` only build and verify, they do not publish anything.

```sh
git tag v1.0.0
git push origin v1.0.0
```

## How it works

Two Quick Look app extensions, both reading the same small parser (`Shared/RAFReader.swift`):

- `RAFThumbnail` implements `QLThumbnailProvider` for Finder icons and thumbnails.
- `RAFPreview` implements `QLPreviewProvider` (via `QLPreviewingController`) for the spacebar preview panel.

Neither one touches the compressed RAW sensor data.
A Fujifilm RAF file's header points to an embedded, uncompressed JPEG preview, and both extensions just read that out and hand it to the system.
That keeps the whole thing to a couple hundred lines of Swift with no image-processing dependency.

[PLAN.md](PLAN.md) has the full design writeup, including the RAF header layout, the two real bugs that were fixed during development, and why some approaches that looked plausible did not work.
[STATUS.md](STATUS.md) has the verification notes.

## License

MIT. See [LICENSE](LICENSE).

## Credits

Inspired by my friend David M., who got me into vibecoding.

This project was written entirely by [Claude Code](https://claude.com/claude-code), including the reverse-engineering of the RAF file format, the two Quick Look extensions, and every debugging session in between, while I watched YouTube.

