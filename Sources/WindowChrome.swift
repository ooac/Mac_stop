import AppKit
import SwiftUI

struct HardwareWindowBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> BackdropEffectView {
        let view = BackdropEffectView()
        view.material = .windowBackground
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ nsView: BackdropEffectView, context: Context) {}
}

final class BackdropEffectView: NSVisualEffectView {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        window.styleMask.insert(.fullSizeContentView)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.standardWindowButton(.zoomButton)?.isEnabled = false
    }
}

@MainActor
enum VectorIconCache {
    private static var images: [String: NSImage] = [:]

    static func image(named name: String) -> NSImage {
        if let cached = images[name] {
            return cached
        }
        guard let url = Bundle.main.url(forResource: name, withExtension: "svg"),
              let loaded = NSImage(contentsOf: url) else {
            preconditionFailure("无法加载矢量图标资源 \(name).svg")
        }
        loaded.isTemplate = true
        images[name] = loaded
        return loaded
    }
}

struct VectorIcon: View {
    let name: String
    let size: CGFloat

    var body: some View {
        Image(nsImage: VectorIconCache.image(named: name))
            .renderingMode(.template)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
