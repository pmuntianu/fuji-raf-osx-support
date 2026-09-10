import SwiftUI

/// This window has no function of its own. Its only job is to exist so the app can be launched once,
/// which is what registers the Thumbnail and Preview extensions with PluginKit. Nothing here needs to
/// grow into a settings UI - see PLAN.md section 12.
struct ContentView: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "camera.aperture")
                .font(.system(size: 48))
            Text("RAF Quick Look")
                .font(.title2).bold()
            Text("Adds Finder thumbnails and spacebar previews for Fujifilm RAF files.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Text("Nothing to do here - just leave this running once so macOS registers the extensions, then quit.")
                .font(.footnote)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
        }
        .padding(40)
        .frame(width: 360)
    }
}

#Preview {
    ContentView()
}
