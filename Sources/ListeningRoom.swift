import SceneKit
import SwiftUI

final class RoomPresentation: ObservableObject {
    @Published var presented = false
}

struct ListeningRoom: NSViewRepresentable {
    let skin: StudioSkin
    let model: TubeModel
    let pressing: Pressing
    let artwork: CGImage?
    let spinning: Bool
    let glowing: Bool
    var exit: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var reducedMotion

    func makeNSView(context: Context) -> RoomView {
        RoomView(frame: .zero)
    }

    func updateNSView(_ view: RoomView, context: Context) {
        view.configure(self, animate: !reducedMotion)
    }
}

final class RoomView: SCNView {
    private let lens = SCNNode()
    private var yaw = -0.09
    private var elevation = 0.44
    private var previous: ListeningRoom?
    private var animated = false

    override func layout() {
        super.layout()
        positionCamera()
    }

    override var acceptsFirstResponder: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.makeFirstResponder(self)
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { previous?.exit() }
    }

    override func cancelOperation(_ sender: Any?) {
        previous?.exit()
    }

    override func mouseDragged(with event: NSEvent) {
        yaw = min(0.46, max(-0.46, yaw - event.deltaX * 0.004))
        elevation = min(0.98, max(0.22, elevation + event.deltaY * 0.004))
        positionCamera()
    }

    private func positionCamera() {
        guard bounds.height > 0 else { return }
        let aspect = bounds.width / bounds.height
        let distance = 15.2 * max(1, 1.6 / aspect)
        lens.position = SCNVector3(distance * sin(yaw) * cos(elevation),
                                   1.1 + distance * sin(elevation),
                                   distance * cos(yaw) * cos(elevation))
        lens.look(at: SCNVector3(0, 1.1, 0))
    }

    func configure(_ state: ListeningRoom, animate: Bool) {
        if let previous, previous.skin == state.skin, previous.model == state.model,
           previous.pressing == state.pressing, previous.artwork === state.artwork,
           previous.spinning == state.spinning, previous.glowing == state.glowing,
           animated == animate { return }
        previous = state
        animated = animate
        let room = RoomBuilder(state: state, animate: animate)
        lens.removeFromParentNode()
        lens.camera = SCNCamera()
        lens.camera?.fieldOfView = 30
        lens.camera?.zNear = 0.1
        room.scene.rootNode.addChildNode(lens)
        scene = room.scene
        pointOfView = lens
        antialiasingMode = .multisampling4X
        preferredFramesPerSecond = 30
        isPlaying = state.spinning && animate
        positionCamera()
    }
}

@MainActor
private final class RoomBuilder {
    let scene = SCNScene()
    let state: ListeningRoom
    let animate: Bool
    private let steel = SCNMaterial()
    private let black = SCNMaterial()
    private let trim = SCNMaterial()
    private let plinth = SCNMaterial()

    init(state: ListeningRoom, animate: Bool) {
        self.state = state
        self.animate = animate
        let lightRoom = state.skin == .porcelain || state.skin == .chrome
        let backdrop = photo(lightRoom ? "daylight" : "room")
        scene.background.contents = backdrop
        scene.lightingEnvironment.contents = backdrop
        scene.lightingEnvironment.intensity = 0.45
        finish(steel, NSColor(white: 0.76, alpha: 1), metal: 0.88, roughness: 0.24)
        finish(black, NSColor(white: 0.105, alpha: 1), metal: 0.34, roughness: 0.35)
        finish(trim, NSColor(state.skin.palette.accent), metal: 0.65, roughness: 0.26)
        finish(plinth, photo(SurfaceMaterial.plinth(for: state.skin).rawValue),
               metal: state.skin == .chrome ? 0.77 : 0.12, roughness: 0.38)
        let desk = SCNMaterial()
        let surface: String = switch state.skin {
        case .studio: "anodized"
        case .graphite: "powder"
        case .porcelain: "porcelain"
        case .chrome, .walnut: "walnut"
        }
        finish(desk, photo(surface), metal: 0.05, roughness: 0.57)
        box(scene.rootNode, desk, 20, 0.39, 9, 0, -0.195, 0, bevel: 0.07)
        light(.ambient, 160, 0, 5, 0, warm: !lightRoom)
        light(.spot, 680, -4, 9, 4, warm: !lightRoom)
        light(.omni, 245, 4, 5, -3, warm: state.skin == .walnut)
        buildDeck()
        buildAmplifier()
    }

    private func photo(_ name: String) -> NSImage {
        guard let file = Bundle.main.url(forResource: name, withExtension: "jpg", subdirectory: "Materials"),
              let image = NSImage(contentsOf: file) else { return NSImage(size: NSSize(width: 1, height: 1)) }
        return image
    }

    private func finish(_ material: SCNMaterial, _ surface: Any, metal: CGFloat, roughness: CGFloat) {
        material.lightingModel = .physicallyBased
        material.diffuse.contents = surface
        material.metalness.contents = metal
        material.roughness.contents = roughness
    }

    private func light(_ kind: SCNLight.LightType, _ intensity: CGFloat,
                       _ x: CGFloat, _ y: CGFloat, _ z: CGFloat, warm: Bool) {
        let node = SCNNode()
        let source = SCNLight()
        source.type = kind
        source.temperature = warm ? 3850 : 5900
        source.intensity = intensity
        if kind == .spot {
            source.spotOuterAngle = 85
            source.spotInnerAngle = 55
            source.castsShadow = true
            source.shadowRadius = 6
            source.shadowSampleCount = 16
            source.shadowMapSize = CGSize(width: 2048, height: 2048)
            source.shadowColor = NSColor.black.withAlphaComponent(0.65)
        }
        node.light = source
        node.position = SCNVector3(x, y, z)
        scene.rootNode.addChildNode(node)
        node.look(at: SCNVector3Zero)
    }

    @discardableResult
    private func part(_ parent: SCNNode, _ geometry: SCNGeometry, _ material: SCNMaterial,
                      _ x: CGFloat, _ y: CGFloat, _ z: CGFloat) -> SCNNode {
        geometry.materials = [material]
        let node = SCNNode(geometry: geometry)
        node.position = SCNVector3(x, y, z)
        if material.transparency < 1 {
            node.opacity = 0.68
            node.castsShadow = false
        }
        parent.addChildNode(node)
        return node
    }

    private func box(_ parent: SCNNode, _ material: SCNMaterial, _ w: CGFloat, _ h: CGFloat,
                     _ d: CGFloat, _ x: CGFloat, _ y: CGFloat, _ z: CGFloat, bevel: CGFloat = 0.015) {
        part(parent, SCNBox(width: w, height: h, length: d, chamferRadius: bevel), material, x, y, z)
    }

    @discardableResult
    private func drum(_ parent: SCNNode, _ material: SCNMaterial, _ r: CGFloat, _ h: CGFloat,
                      _ x: CGFloat, _ y: CGFloat, _ z: CGFloat) -> SCNNode {
        let cylinder = SCNCylinder(radius: r, height: h)
        cylinder.radialSegmentCount = r > 1 ? 128 : 40
        return part(parent, cylinder, material, x, y, z)
    }

    private func chassis(x: CGFloat, z: CGFloat, width: CGFloat, depth: CGFloat) -> SCNNode {
        let base = SCNNode()
        base.position = SCNVector3(x, 0, z)
        scene.rootNode.addChildNode(base)
        let shadow = SCNMaterial()
        shadow.lightingModel = .constant
        shadow.diffuse.contents = NSColor.black.withAlphaComponent(0.56)
        shadow.writesToDepthBuffer = false
        let contact = SCNPlane(width: width, height: depth)
        contact.cornerRadius = 0.15
        part(base, contact, shadow, 0, 0.003, 0).eulerAngles.x = -.pi / 2
        for side: CGFloat in [-1, 1] {
            for end: CGFloat in [-1, 1] {
                let a = side * (width / 2 - 0.35)
                let b = end * (depth / 2 - 0.35)
                drum(base, black, 0.22, 0.18, a, 0.09, b)
                drum(base, steel, 0.23, 0.055, a, 0.13, b)
                drum(base, steel, 0.044, 0.015, a, 0.71, b)
            }
        }
        box(base, black, width - 0.1, 0.1, depth - 0.1, 0, 0.21, 0)
        box(base, plinth, width, 0.46, depth, 0, 0.48, 0, bevel: 0.06)
        return base
    }

    private func buildDeck() {
        let deck = chassis(x: -2.39, z: 0.25, width: 5.5, depth: 4.24)
        drum(deck, black, 1.94, 0.12, -0.46, 0.77, 0)
        drum(deck, steel, 1.92, 0.15, -0.46, 0.9, 0)
        drum(deck, black, 1.9, 0.05, -0.46, 0.99, 0)
        for index in 0..<96 {
            let angle = CGFloat(index) * .pi / 48
            drum(deck, black, 0.022, 0.042, -0.46 + 1.916 * cos(angle), 0.9, 1.916 * sin(angle))
        }
        let renderer = ImageRenderer(content: RecordView(skin: state.skin, artwork: state.artwork,
                                                        pressing: state.pressing).frame(width: 640, height: 640))
        renderer.scale = 2
        let vinyl = SCNMaterial()
        finish(vinyl, renderer.cgImage as Any? ?? NSColor.black,
               metal: 0.13, roughness: 0.26)
        vinyl.diffuse.intensity = 0.64
        vinyl.diffuse.mipFilter = .linear
        vinyl.diffuse.maxAnisotropy = 8
        let record = drum(deck, vinyl, 1.88, 0.024, -0.46, 1.028, 0)
        if state.spinning && animate {
            record.runAction(.repeatForever(.rotateBy(x: 0, y: -2 * .pi, z: 0, duration: 1.8)))
        }
        drum(deck, steel, 0.047, 0.11, -0.46, 1.089, 0)
        drum(deck, black, 0.33, 0.29, 1.94, 0.85, -1.21)
        drum(deck, steel, 0.26, 0.3, 1.94, 1.12, -1.21)
        for step in 0..<5 {
            drum(deck, black, 0.264, 0.014, 1.94, 1.01 + CGFloat(step) * 0.045, -1.21)
        }
        drum(deck, steel, 0.083, 0.48, 1.91, 0.95, 0.59)
        box(deck, black, 0.27, 0.06, 0.11, 1.91, 1.21, 0.59)
        let arm = SCNNode()
        arm.position = SCNVector3(1.94, 1.32, -1.21)
        deck.addChildNode(arm)
        arm.eulerAngles.y = state.spinning ? -0.46 : -0.022
        drum(arm, steel, 0.044, 3.04, 0, 0, 0.98).eulerAngles.x = .pi / 2
        drum(arm, black, 0.17, 0.39, 0, 0, -0.4).eulerAngles.x = .pi / 2
        drum(arm, trim, 0.176, 0.04, 0, 0, -0.25).eulerAngles.x = .pi / 2
        box(arm, black, 0.22, 0.15, 0.42, 0, -0.055, 2.5)
        box(arm, trim, 0.17, 0.08, 0.19, 0, -0.16, 2.61)
        drum(arm, steel, 0.009, 0.08, 0, -0.24, 2.62)
        for i in 0..<5 {
            drum(arm, steel, 0.173, 0.011, 0, 0, -0.54 + CGFloat(i) * 0.046).eulerAngles.x = .pi / 2
        }
        for x: CGFloat in [1.7, 2.25] {
            drum(deck, black, 0.2, 0.08, x, 0.75, 1.58)
            drum(deck, steel, 0.16, 0.11, x, 0.83, 1.58)
            box(deck, black, 0.014, 0.006, 0.09, x, 0.887, 1.5)
        }
    }

    private func buildAmplifier() {
        let amp = chassis(x: 2.91, z: -0.36, width: 4.35, depth: 3.32)
        box(amp, steel, 4.24, 0.075, 3.19, 0, 0.74, 0)
        for slot in 0..<24 {
            box(amp, black, 0.049, 0.008, 0.26, -1.84 + CGFloat(slot) * 0.16, 0.782, 1.33)
        }
        for x: CGFloat in [-1.29, 0, 1.29] {
            box(amp, black, 1.08, 0.94, 1.17, x, 1.24, -0.81, bevel: 0.09)
            for slot in 0..<9 {
                box(amp, steel, 0.026, 0.005, 0.82, x - 0.36 + CGFloat(slot) * 0.09, 1.713, -0.81)
            }
            box(amp, trim, 1.09, 0.032, 1.18, x, 1.56, -0.81)
        }
        let glass = SCNMaterial()
        finish(glass, NSColor(white: 0.77, alpha: 1), metal: 0.35, roughness: 0.12)
        glass.transparencyMode = .dualLayer
        glass.blendMode = .alpha
        glass.transparency = 0.48
        glass.diffuse.contents = NSColor(white: 0.26, alpha: 0.85)
        glass.fresnelExponent = 2.4
        glass.writesToDepthBuffer = false
        let filament = SCNMaterial()
        filament.diffuse.contents = NSColor.darkGray
        if state.glowing {
            filament.emission.contents = NSColor.orange
            light(.omni, 18, 2.91, 1.58, 0.48, warm: true)
        }
        let radius: CGFloat = switch state.model {
        case .singleEnded: 0.38
        case .pushPull: 0.30
        case .chime: 0.215
        }
        for x: CGFloat in [-1.47, -0.49, 0.49, 1.47] {
            let r = state.model == .singleEnded && abs(x) < 1 ? 0.19 : radius
            let h = 0.65 + r * 2
            drum(amp, black, r + 0.045, 0.18, x, 0.87, 0.67)
            drum(amp, steel, r + 0.02, 0.045, x, 0.95, 0.67)
            for ring in 0..<4 {
                drum(amp, steel, r * 0.95, 0.012, x, 0.81 + CGFloat(ring) * 0.033, 0.67)
            }
            let bulb = SCNCapsule(capRadius: r, height: h + r)
            part(amp, bulb, glass, x, 0.96 + (h - r) / 2, 0.67).renderingOrder = 10
            for wire in 0..<8 {
                let angle = CGFloat(wire) * .pi / 4
                drum(amp, steel, 0.007, h * 0.7, x + r * 0.75 * cos(angle), 0.96 + h * 0.42,
                     0.67 + r * 0.75 * sin(angle))
            }
            for side: CGFloat in [-1, 1] {
                box(amp, black, r * 0.54, h * 0.61, r, x + side * r * 0.44, 0.98 + h * 0.4, 0.67)
                drum(amp, filament, 0.018, h * 0.75, x + side * r * 0.16, 0.99 + h * 0.4, 0.67 + r * 0.58)
            }
            for level: CGFloat in [0.12, 0.71, 0.78] {
                drum(amp, steel, r * 0.79, 0.023, x, 0.99 + h * level, 0.67)
            }
        }
        for x: CGFloat in [-1.5, 1.5] {
            for i in 0...16 {
                let a = CGFloat(i) * .pi / 12 - .pi / 6
                let tick = part(amp, SCNSphere(radius: 0.009), trim,
                                x + 0.258 * cos(a), 0.48 + 0.207 * sin(a), 1.667)
                tick.castsShadow = false
            }
            drum(amp, black, 0.22, 0.09, x, 0.48, 1.68).eulerAngles.x = .pi / 2
            drum(amp, steel, 0.19, 0.21, x, 0.48, 1.79).eulerAngles.x = .pi / 2
            box(amp, black, 0.017, 0.09, 0.01, x, 0.6, 1.898)
        }
        box(amp, black, 1.38, 0.28, 0.036, 0, 0.48, 1.68)
        let badge = SCNText(string: state.model.name, extrusionDepth: 0.1)
        badge.font = .systemFont(ofSize: 10, weight: .medium)
        let logo = part(amp, badge, trim, 0, 0.48, 1.71)
        let (low, high) = logo.boundingBox
        logo.pivot = SCNMatrix4MakeTranslation((low.x + high.x) / 2, (low.y + high.y) / 2, 0)
        logo.scale = SCNVector3(0.016, 0.016, 0.016)
    }
}
