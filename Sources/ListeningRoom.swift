import Combine
import ImageIO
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
    var meter: MeterDisplay? = nil
    var thermals: TubeThermals? = nil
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
    private var clock: AnyCancellable?
    private var illumination: RoomLighting?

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

    func updateLighting() {
        guard let previous else { return }
        illumination?.update(previous, animate: animated, time: ProcessInfo.processInfo.systemUptime)
    }

    func configure(_ state: ListeningRoom, animate: Bool) {
        if let previous, previous.skin == state.skin, previous.model == state.model,
           previous.pressing == state.pressing, previous.artwork === state.artwork,
           previous.spinning == state.spinning, previous.glowing == state.glowing,
           animated == animate {
            self.previous = state
            return
        }
        previous = state
        animated = animate
        let room = RoomBuilder(state: state, animate: animate)
        lens.removeFromParentNode()
        lens.camera = SCNCamera()
        lens.camera?.fieldOfView = 30
        lens.camera?.zNear = 0.1
        lens.camera?.zFar = 80
        lens.camera?.wantsHDR = true
        lens.camera?.wantsExposureAdaptation = false
        lens.camera?.screenSpaceAmbientOcclusionIntensity = 1.4
        lens.camera?.screenSpaceAmbientOcclusionRadius = 0.55
        lens.camera?.screenSpaceAmbientOcclusionBias = 0.012
        lens.camera?.vignettingIntensity = 0.27
        lens.camera?.vignettingPower = 1.6
        lens.camera?.bloomIntensity = 0.16
        lens.camera?.bloomThreshold = 1.2
        room.scene.rootNode.addChildNode(lens)
        clock = nil
        illumination = room.illumination
        scene = room.scene
        pointOfView = lens
        antialiasingMode = .multisampling4X
        preferredFramesPerSecond = 30
        isPlaying = state.spinning && animate
        updateLighting()
        if animate && state.glowing {
            clock = Timer.publish(every: 1.0 / 30, on: .main, in: .common).autoconnect()
                .sink { [weak self] _ in self?.updateLighting() }
        }
        positionCamera()
    }
}

@MainActor
private final class RoomLighting {
    var needle: SCNNode?
    var tubes: [(SCNMaterial, SCNNode, SCNLight)] = []

    func update(_ state: ListeningRoom, animate: Bool, time: Double) {
        let motion = animate && state.glowing ? state.meter?.motion ?? AmplifierMotion() : AmplifierMotion()
        SCNTransaction.begin()
        SCNTransaction.disableActions = true
        needle?.eulerAngles.z = -AmplifierMotion.angle(motion.position)
        for (i, tube) in tubes.enumerated() {
            let heat = state.thermals?.glow(of: i, at: time, reducedMotion: !animate) ?? (state.glowing ? 1 : 0)
            let pulse = motion.pulse(i)
            let shimmer = animate ? 0.06 * sin(time * 2.9 + Double(i) * 0.8) : 0
            let intensity = heat * (0.48 + shimmer + 0.96 * pulse)
            tube.0.emission.intensity = 4.6 * intensity
            tube.1.isHidden = intensity < 0.001
            tube.1.opacity = min(1, intensity * 0.86)
            tube.2.intensity = 1.55 * intensity
        }
        SCNTransaction.commit()
    }
}

@MainActor
private final class RoomBuilder {
    let scene = SCNScene()
    let illumination = RoomLighting()
    let state: ListeningRoom
    let animate: Bool
    private let keyPosition = SCNVector3(-6, 8, 3)
    private let fillPosition = SCNVector3(5, 6, -5)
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
        finish(steel, NSColor(white: 0.69, alpha: 1), metal: 0.88, roughness: 0.24)
        finish(black, NSColor(white: 0.105, alpha: 1), metal: 0.34, roughness: 0.35)
        finish(trim, NSColor(state.skin.palette.accent), metal: 0.65, roughness: 0.26)
        finish(plinth, photo(state.skin == .walnut ? "veneer" : SurfaceMaterial.plinth(for: state.skin).rawValue),
               metal: state.skin == .chrome ? 0.77 : 0.12, roughness: 0.38)
        let desk = SCNMaterial()
        let surface: String = switch state.skin {
        case .studio: "anodized"
        case .graphite: "powder"
        case .porcelain, .chrome, .walnut: "veneer"
        }
        finish(desk, photo(surface), metal: 0.05, roughness: 0.57)
        RoomFinish.grain.apply(desk, repeatX: 5, repeatY: 4)
        RoomFinish.satin.apply(steel)
        RoomFinish.enamel.apply(black)
        (state.skin == .walnut ? RoomFinish.grain : .enamel).apply(plinth, repeatX: 2)
        if state.skin == .porcelain {
            desk.diffuse.intensity = 0.75
        }
        box(scene.rootNode, desk, 20, 0.39, 9, 0, -0.195, 0, bevel: 0.07)
        light(.omni, 135, 2, 2.8, 7, warm: false)
        light(.ambient, 95, 0, 5, 0, warm: !lightRoom)
        light(.spot, state.skin == .porcelain ? 370 : 540, keyPosition.x, keyPosition.y, keyPosition.z, warm: !lightRoom)
        light(.omni, 105, fillPosition.x, fillPosition.y, fillPosition.z, warm: state.skin == .walnut)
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
        material.diffuse.mipFilter = .linear
        material.diffuse.maxAnisotropy = 12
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
            source.shadowRadius = 10
            source.shadowBias = 0.003
            source.shadowMode = .deferred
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
        let edge = min(bevel, min(w, h, d) * 0.49)
        let shape = SCNBox(width: w, height: h, length: d, chamferRadius: edge)
        shape.chamferSegmentCount = edge > 0.03 ? 6 : 2
        part(parent, shape, material, x, y, z)
    }

    @discardableResult
    private func drum(_ parent: SCNNode, _ material: SCNMaterial, _ r: CGFloat, _ h: CGFloat,
                      _ x: CGFloat, _ y: CGFloat, _ z: CGFloat) -> SCNNode {
        let cylinder = SCNCylinder(radius: r, height: h)
        cylinder.radialSegmentCount = r > 1 ? 192 : 56
        return part(parent, cylinder, material, x, y, z)
    }

    private func contactShadow(_ parent: SCNNode, width: CGFloat, depth: CGFloat,
                               x: CGFloat = 0, y: CGFloat = 0.004, z: CGFloat = 0, round: Bool = false) {
        let shade = SCNMaterial()
        shade.lightingModel = .constant
        shade.diffuse.contents = NSColor.black
        shade.transparency = 0.99
        shade.writesToDepthBuffer = false
        let metric = round ? "length(p)" : "length(max(p - 0.57, float2(0.0))) + 0.57"
        shade.shaderModifiers = [.fragment: """
            #pragma transparent
            #pragma body
            float2 p = abs(_surface.diffuseTexcoord * 2.0 - 1.0);
            float distanceFromCenter = \(metric);
            float shadowAlpha = 1.0 - smoothstep(0.59, 1.0, distanceFromCenter);
            _output.color = float4(0.0, 0.0, 0.0, shadowAlpha * 0.87);
            """]
        let plane = SCNPlane(width: width * 1.31, height: depth * 1.34)
        let node = part(parent, plane, shade, x, y, z)
        node.eulerAngles.x = -.pi / 2
        node.opacity = 1
    }

    private func amplifierBase(x: CGFloat, z: CGFloat, width: CGFloat, depth: CGFloat) -> SCNNode {
        let base = SCNNode()
        base.position = SCNVector3(x, 0, z)
        scene.rootNode.addChildNode(base)
        contactShadow(base, width: width, depth: depth)
        for side: CGFloat in [-1, 1] {
            for end: CGFloat in [-1, 1] {
                let a = side * (width / 2 - 0.35)
                let b = end * (depth / 2 - 0.35)
                drum(base, black, 0.22, 0.18, a, 0.09, b)
                drum(base, steel, 0.23, 0.055, a, 0.13, b)
            }
        }
        return base
    }

    private func buildDeck() {
        let deck = SCNNode()
        deck.position = SCNVector3(-2.38, 0, 0.24)
        scene.rootNode.addChildNode(deck)
        if state.skin == .porcelain {
            contactShadow(deck, width: 4.26, depth: 4.26, x: -0.46, round: true)
            contactShadow(deck, width: 0.98, depth: 0.98, x: 2.06, z: 1.51, round: true)
        } else {
            contactShadow(deck, width: 5.49, depth: 4.35)
        }
        let brushed = SCNMaterial()
        finish(brushed, photo("brushed"), metal: 0.72, roughness: 0.31)
        RoomFinish.satin.apply(brushed, repeatX: 2, repeatY: 2)
        let brass = SCNMaterial()
        finish(brass, NSColor(red: 0.83, green: 0.62, blue: 0.32, alpha: 1), metal: 0.86, roughness: 0.28)

        switch state.skin {
        case .walnut:
            // Solid cheeks, rebated motor board and a separate brass fascia.
            feet(deck, span: 2.36, depth: 1.8)
            box(deck, plinth, 5.56, 0.69, 4.52, 0, 0.525, 0, bevel: 0.085)
            box(deck, black, 5.22, 0.055, 4.19, 0, 0.88, 0)
            box(deck, brushed, 5.15, 0.046, 4.12, 0, 0.912, 0)
            box(deck, brass, 5.35, 0.025, 0.018, 0, 0.735, 2.26)
            box(deck, black, 1.62, 0.33, 0.036, -1.67, 0.47, 2.267)
            inscription(deck, "V I N Y L   T O N E", brass, -1.67, 0.47, 2.29, scale: 0.012)
            for x: CGFloat in [1.21, 1.81, 2.34] {
                dial(deck, brass, x, 0.48, 2.27, radius: 0.2)
            }
            rotatingAssembly(deck, surface: 0.935, rim: brass, strobe: false)
            pivotArm(deck, surface: 0.935, metal: steel, curved: true)
        case .graphite:
            feet(deck, span: 2.42, depth: 1.83)
            box(deck, black, 5.57, 0.39, 4.62, 0, 0.375, 0, bevel: 0.12)
            box(deck, plinth, 5.62, 0.26, 4.65, 0, 0.69, 0, bevel: 0.07)
            rotatingAssembly(deck, surface: 0.82, rim: steel, strobe: true)
            pivotArm(deck, surface: 0.82, metal: steel, curved: true)
            box(deck, black, 0.41, 0.035, 2.13, 2.46, 0.84, 0.74)
            box(deck, steel, 0.035, 0.02, 1.87, 2.43, 0.865, 0.74)
            for i in -8...8 {
                box(deck, steel, i.isMultiple(of: 4) ? 0.12 : 0.064, 0.01, 0.012,
                    2.56, 0.865, 0.74 + CGFloat(i) * 0.109)
            }
            box(deck, brushed, 0.31, 0.14, 0.2, 2.43, 0.92, 0.92)
            box(deck, trim, 0.28, 0.012, 0.028, 2.43, 0.996, 0.92)
            drum(deck, black, 0.225, 0.14, -2.47, 0.89, 1.22)
            drum(deck, trim, 0.18, 0.04, -2.47, 0.975, 1.22)
            box(deck, brushed, 0.54, 0.12, 0.43, -2.34, 0.88, 1.87)
            for x: CGFloat in [-1.79, -1.46] {
                box(deck, black, 0.29, 0.08, 0.2, x, 0.86, 2.04)
            }
        case .porcelain:
            // A circular ceramic body and freestanding motor, with no rectangular base.
            for (x, z): (CGFloat, CGFloat) in [(-1.57, 1.09), (-1.57, -1.09), (1.67, -1.15)] {
                drum(deck, steel, 0.26, 0.26, x, 0.13, z)
            }
            drum(deck, plinth, 2.08, 0.36, -0.46, 0.44, 0)
            drum(deck, steel, 2.055, 0.036, -0.46, 0.288, 0)
            drum(deck, plinth, 0.67, 0.36, 1.89, 0.44, -1.21)
            box(deck, plinth, 1.65, 0.35, 0.79, 1.22, 0.44, -1.13, bevel: 0.15)
            drum(deck, plinth, 0.31, 0.61, 1.91, 0.305, 0.59)
            drum(deck, plinth, 0.42, 0.67, 2.06, 0.335, 1.51)
            drum(deck, steel, 0.31, 0.075, 2.06, 0.71, 1.51)
            drum(deck, trim, 0.12, 0.018, 2.06, 0.76, 1.51)
            rotatingAssembly(deck, surface: 0.62, rim: plinth, strobe: false)
            pivotArm(deck, surface: 0.62, metal: black, curved: false)
        case .chrome:
            feet(deck, span: 2.33, depth: 1.72)
            box(deck, black, 5.17, 0.24, 3.99, 0, 0.3, 0)
            box(deck, brushed, 5.51, 0.19, 4.25, 0, 0.515, 0, bevel: 0.035)
            box(deck, black, 5.38, 0.024, 0.05, 0, 0.51, 2.12)
            rotatingAssembly(deck, surface: 0.61, rim: steel, strobe: false)
            linearArm(deck, brushed)
            for i in 0..<6 {
                box(deck, i == 0 ? trim : steel, 0.36, 0.052, 0.215,
                    0.43 + CGFloat(i) * 0.393, 0.64, 1.91)
            }
        case .studio:
            feet(deck, span: 2.28, depth: 1.69)
            box(deck, black, 5.34, 0.31, 4.14, 0, 0.33, 0, bevel: 0.12)
            box(deck, plinth, 5.47, 0.29, 4.32, 0, 0.615, 0, bevel: 0.135)
            box(deck, trim, 5.14, 0.012, 0.02, 0, 0.523, 2.16)
            rotatingAssembly(deck, surface: 0.76, rim: black, strobe: false)
            pivotArm(deck, surface: 0.76, metal: black, curved: false)
            box(deck, black, 0.89, 0.045, 0.64, 1.98, 0.78, 1.67)
            drum(deck, trim, 0.259, 0.12, 1.98, 0.859, 1.67)
            drum(deck, black, 0.227, 0.069, 1.98, 0.949, 1.67)
            inscription(deck, "S T U D I O", trim, -1.98, 0.36, 2.08, scale: 0.014)
        }
    }

    private func feet(_ deck: SCNNode, span: CGFloat, depth: CGFloat) {
        for x in [-span, span] {
            for z in [-depth, depth] {
                drum(deck, black, 0.24, 0.19, x, 0.095, z)
                drum(deck, steel, 0.242, 0.024, x, 0.105, z)
            }
        }
    }

    private func dial(_ deck: SCNNode, _ metal: SCNMaterial, _ x: CGFloat, _ y: CGFloat,
                      _ z: CGFloat, radius: CGFloat) {
        drum(deck, black, radius + 0.024, 0.038, x, y, z).eulerAngles.x = .pi / 2
        drum(deck, metal, radius, 0.17, x, y, z + 0.09).eulerAngles.x = .pi / 2
        let face = (metal.copy() as? SCNMaterial) ?? SCNMaterial()
        if metal !== black {
            // Radial machining catches broad reflections across the dial face.
            face.shaderModifiers = [.fragment: """
                float2 v = _surface.diffuseTexcoord - 0.5;
                float2 direction = v / max(length(v), 0.0001);
                float axis = dot(direction, normalize(float2(0.55,0.85) + _surface.view.xy));
                float lobe = pow(abs(axis), 8.0) + 0.48 * pow(1.0-axis*axis, 6.0);
                _output.color.rgb += (0.035 + 0.32*lobe) * _surface.diffuse.rgb;
                """]
        }
        drum(deck, face, radius * 0.87, 0.01, x, y, z + 0.179).eulerAngles.x = .pi / 2
        let lip = SCNTorus(ringRadius: radius * 0.91, pipeRadius: 0.007)
        lip.pipeSegmentCount = 6
        part(deck, lip, steel, x, y, z + 0.176).eulerAngles.x = .pi / 2
        box(deck, metal === black ? steel : black, 0.015, radius * 0.43, 0.009,
            x, y + radius * 0.58, z + 0.187)
        let graduations = SCNNode()
        for i in -6...6 {
            let a = CGFloat(i) * 0.365
            let distance = radius + 0.055
            let tick = SCNBox(width: 0.009, height: i.isMultiple(of: 3) ? 0.052 : 0.027,
                              length: 0.005, chamferRadius: 0)
            part(graduations, tick, steel, x + sin(a)*distance, y + cos(a)*distance, z).eulerAngles.z = -a
        }
        deck.addChildNode(graduations.flattenedClone())
    }

    private func inscription(_ parent: SCNNode, _ title: String, _ material: SCNMaterial,
                             _ x: CGFloat, _ y: CGFloat, _ z: CGFloat, scale: CGFloat) {
        let badge = SCNText(string: title, extrusionDepth: 0.1)
        badge.font = .systemFont(ofSize: 10, weight: .medium)
        let logo = part(parent, badge, material, x, y, z)
        let (low, high) = logo.boundingBox
        logo.pivot = SCNMatrix4MakeTranslation((low.x + high.x) / 2, (low.y + high.y) / 2, 0)
        logo.scale = SCNVector3(scale, scale, scale)
    }

    private func rotatingAssembly(_ base: SCNNode, surface: CGFloat, rim: SCNMaterial, strobe: Bool) {
        let deck = SCNNode()
        deck.position.y = surface - 0.71
        base.addChildNode(deck)
        contactShadow(deck, width: 3.94, depth: 3.94, x: -0.46, y: 0.716, round: true)
        drum(deck, black, 1.94, 0.12, -0.46, 0.77, 0)
        drum(deck, rim, 1.92, 0.15, -0.46, 0.9, 0)
        drum(deck, black, 1.9, 0.05, -0.46, 0.99, 0)
        if strobe {
            let marks = SCNNode()
            for index in 0..<96 {
                let angle = CGFloat(index) * .pi / 48
                drum(marks, black, 0.022, 0.042, -0.46 + 1.916 * cos(angle), 0.9, 1.916 * sin(angle))
            }
            deck.addChildNode(marks.flattenedClone())
        } else {
            for y: CGFloat in [0.842, 0.948] {
                drum(deck, steel, 1.924, 0.012, -0.46, y, 0)
            }
        }
        let renderer = ImageRenderer(content: RecordView(skin: state.skin, artwork: state.artwork,
                                                        pressing: state.pressing, unlit: true).frame(width: 640, height: 640))
        renderer.scale = 2
        let vinyl = SCNMaterial()
        finish(vinyl, renderer.cgImage as Any? ?? NSColor.black,
               metal: 0.13, roughness: 0.26)
        vinyl.diffuse.intensity = 0.59
        // Circular grooves have a world-space tangent independent of the rotating label.
        // The light half-vector is perpendicular to that tangent at the reflection.
        vinyl.shaderModifiers = [.fragment: """
            #pragma arguments
            float3 keyPosition;
            float3 fillPosition;
            float3 keyTint;
            #pragma body
            float3 point = (scn_frame.inverseViewTransform * float4(_surface.position, 1.0)).xyz;
            float2 radial = point.xz - scn_node.modelTransform[3].xz;
            float radius = length(radial);
            float2 groove = float2(-radial.y, radial.x) / max(radius, 0.0001);
            float3 eye = normalize(scn_frame.inverseViewTransform[3].xyz - point);
            float3 key = normalize(keyPosition - point);
            float3 fill = normalize(fillPosition - point);
            float a = dot(groove, normalize(eye + key).xz);
            float b = dot(groove, normalize(eye + fill).xz);
            float band = smoothstep(0.57, 0.635, radius) * (1.0 - smoothstep(1.75, 1.83, radius));
            float mainLobe = 0.078 * exp(-70.0 * a*a) + 0.031 * exp(-12.0 * a*a);
            float edgeLobe = 0.043 * exp(-105.0 * b*b);
            float grazing = 1.0 - saturate(eye.y);
            _output.color.rgb += (keyTint * mainLobe + float3(0.78, 0.88, 1.0) * edgeLobe)
                               * band * (0.55 + grazing);
            """]
        let daylight = state.skin == .porcelain || state.skin == .chrome
        let tint = daylight ? SCNVector3(0.95, 0.98, 1) : SCNVector3(1, 0.83, 0.68)
        vinyl.setValue(NSValue(scnVector3: keyPosition), forKey: "keyPosition")
        vinyl.setValue(NSValue(scnVector3: fillPosition), forKey: "fillPosition")
        vinyl.setValue(NSValue(scnVector3: tint), forKey: "keyTint")
        vinyl.diffuse.mipFilter = .linear
        vinyl.diffuse.maxAnisotropy = 8
        let record: SCNNode
        if state.pressing.isLiquid && state.spinning && animate {
            // Twist the liquid along the grooves, leaving the label, rim and world-space light fixed.
            let top = SCNPlane(width: 3.76, height: 3.76)
            top.widthSegmentCount = 64
            top.heightSegmentCount = 64
            vinyl.shaderModifiers?[.geometry] = """
                #pragma body
                float2 p = _geometry.texcoords[0] - 0.5;
                float r = length(p);
                float mask = smoothstep(0.16, 0.25, r) * (1.0 - smoothstep(0.42, 0.49, r));
                float twist = mask * 0.24 * sin(3.49 * scn_frame.time + 12.0*r + 5.0*p.x);
                _geometry.texcoords[0] = 0.5 + cos(twist)*p + sin(twist)*float2(-p.y, p.x);
                """
            vinyl.transparencyMode = .aOne
            vinyl.writesToDepthBuffer = false
            record = SCNNode()
            record.position = SCNVector3(-0.46, 1.04, 0)
            deck.addChildNode(record)
            let face = part(record, top, vinyl, 0, 0, 0)
            face.eulerAngles.x = -.pi / 2
        } else {
            record = drum(deck, vinyl, 1.88, 0.024, -0.46, 1.028, 0)
        }
        if state.spinning && animate {
            record.runAction(.repeatForever(.rotateBy(x: 0, y: -2 * .pi, z: 0, duration: 1.8)))
        }
        drum(deck, steel, 0.047, 0.11, -0.46, 1.089, 0)
    }

    private func linearArm(_ deck: SCNNode, _ brushed: SCNMaterial) {
        box(deck, black, 0.78, 0.22, 3.5, 2.15, 0.72, -0.16)
        for x: CGFloat in [1.92, 2.38] {
            drum(deck, steel, 0.052, 3.42, x, 0.9, -0.16).eulerAngles.x = .pi / 2
        }
        let carriage = SCNNode()
        carriage.position = SCNVector3(2.15, 1.08, state.spinning ? 0.2 : 1.1)
        deck.addChildNode(carriage)
        box(carriage, brushed, 0.77, 0.32, 0.61, 0, 0, 0)
        let reach: CGFloat = state.spinning ? 1.28 : 0.57
        box(carriage, brushed, reach, 0.145, 0.25, -reach / 2, 0.1, 0)
        box(carriage, black, 0.22, 0.16, 0.25, -reach, -0.035, 0)
        box(carriage, trim, 0.12, 0.05, 0.18, -reach, -0.115, 0)
        for x: CGFloat in [-0.29, 0.29] {
            drum(carriage, black, 0.034, 0.012, x, 0.165, -0.19)
        }
        for i in 0...24 {
            let mark: CGFloat = i.isMultiple(of: 4) ? 0.115 : 0.051
            box(deck, steel, mark, 0.009, 0.011, 2.14, 0.836, CGFloat(i) * 0.12 - 1.56)
        }
        box(carriage, black, 0.59, 0.015, 0.08, 0, 0.161, 0.08)
    }

    private func pivotArm(_ base: SCNNode, surface: CGFloat, metal: SCNMaterial, curved: Bool) {
        let deck = SCNNode()
        deck.position.y = surface - 0.71
        base.addChildNode(deck)
        drum(deck, black, 0.36, 0.19, 1.94, 0.8, -1.21)
        drum(deck, steel, 0.3, 0.31, 1.94, 1.04, -1.21)
        for step in 0..<5 {
            drum(deck, black, 0.304, 0.014, 1.94, 0.95 + CGFloat(step) * 0.045, -1.21)
        }
        drum(deck, steel, 0.073, 0.48, 1.91, 0.95, 0.59)
        drum(deck, black, 0.137, 0.047, 1.91, 0.736, 0.59)
        drum(deck, steel, 0.11, 0.021, 1.91, 0.768, 0.59)
        box(deck, black, 0.27, 0.06, 0.11, 1.91, 1.21, 0.59)
        for side: CGFloat in [-1, 1] {
            box(deck, black, 0.046, 0.103, 0.11, 1.91 + side*0.114, 1.275, 0.59)
        }
        let arm = SCNNode()
        arm.position = SCNVector3(1.94, 1.32, -1.21)
        deck.addChildNode(arm)
        arm.eulerAngles.y = state.spinning ? -0.46 : -0.022
        arm.eulerAngles.x = state.spinning ? 0 : -0.034
        drum(arm, black, 0.16, 0.38, 0, 0, 0).eulerAngles.z = .pi / 2
        for side: CGFloat in [-1, 1] {
            drum(arm, steel, 0.095, 0.068, side * 0.21, 0, 0).eulerAngles.z = .pi / 2
        }
        drum(arm, metal, 0.05, 1.68, 0, 0, 0.28).eulerAngles.x = .pi / 2
        if curved {
            // Smooth S bend, tangent to the straight bearing tube at both ends.
            let sections = 24
            func offset(_ t: CGFloat) -> CGFloat { 0.16 * sin(2 * .pi * t) * sin(.pi * t) }
            for index in 0..<sections {
                let t = CGFloat(index) / CGFloat(sections)
                let next = CGFloat(index + 1) / CGFloat(sections)
                let dx = offset(next) - offset(t)
                let dz = 1.38 * (next - t)
                let segment = drum(arm, metal, 0.05, hypot(dx, dz) + 0.013,
                                   (offset(t) + offset(next)) / 2, 0, 1.12 + 0.69 * (next + t))
                segment.eulerAngles = SCNVector3(CGFloat.pi / 2, atan2(dx, dz), 0)
            }
        } else {
            drum(arm, metal, 0.048, 1.39, 0, 0, 1.81).eulerAngles.x = .pi / 2
        }
        drum(arm, black, 0.19, 0.39, 0, 0, -0.4).eulerAngles.x = .pi / 2
        for i in 0..<5 {
            drum(arm, steel, 0.193, 0.012, 0, 0, -0.54 + CGFloat(i) * 0.046).eulerAngles.x = .pi / 2
        }
        drum(arm, steel, 0.079, 0.18, 0, 0, 2.27).eulerAngles.x = .pi / 2
        box(arm, black, 0.22, 0.15, 0.42, 0, -0.055, 2.5)
        box(arm, trim, 0.17, 0.08, 0.19, 0, -0.16, 2.61)
        drum(arm, steel, 0.009, 0.08, 0, -0.24, 2.62)
        box(arm, steel, 0.24, 0.025, 0.046, 0.18, 0.03, 2.49)
        for x: CGFloat in [-0.06, 0.06] {
            drum(arm, steel, 0.024, 0.017, x, 0.024, 2.56)
        }
    }

    // Use the same surface samples as the flat amplifier editor. Only the finish
    // is sampled: the panel, glass, controls and transformers are separate solids.
    private func sample(_ name: String, rect: CGRect, metal: CGFloat, roughness: CGFloat) -> SCNMaterial {
        guard let url = Bundle.main.url(forResource: name, withExtension: "jpg", subdirectory: "Chassis"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)?.cropping(to: rect) else { return black }
        let material = SCNMaterial()
        finish(material, image, metal: metal, roughness: roughness)
        material.diffuse.mipFilter = .linear
        return material
    }

    private func buildAmplifier() {
        let brass = SCNMaterial()
        finish(brass, NSColor(red: 0.87, green: 0.61, blue: 0.34, alpha: 1), metal: 0.76, roughness: 0.31)
        let amp: SCNNode
        switch state.model {
        case .singleEnded:
            amp = amplifierBase(x: 2.91, z: -0.36, width: 4.2, depth: 3.1)
            let bronze = SCNMaterial()
            finish(bronze, NSColor(red: 0.56, green: 0.32, blue: 0.16, alpha: 1), metal: 0.54, roughness: 0.36)
            RoomFinish.satin.apply(bronze, repeatX: 2)
            box(amp, bronze, 4.2, 0.72, 3.1, 0, 0.54, 0, bevel: 0.036)
            box(amp, brass, 4.17, 0.024, 3.07, 0, 0.9, 0)
            box(amp, bronze, 4.13, 0.012, 3.03, 0, 0.917, 0)
            box(amp, brass, 1.45, 0.39, 0.044, 0, 0.54, 1.56, bevel: 0.021)
            box(amp, black, 1.33, 0.31, 0.035, 0, 0.54, 1.58)
            for side: CGFloat in [-1, 1] {
                dial(amp, brass, side * 1.26, 0.54, 1.56, radius: 0.205)
                for y: CGFloat in [0.29, 0.79] {
                    fastener(amp, brass, side * 1.98, y, 1.56)
                }
                for y: CGFloat in [0.41, 0.67] {
                    fastener(amp, brass, side * 0.68, y, 1.602)
                }
                transformer(amp, at: side * 1.21, bottom: 0.93, width: 1.03, height: 0.78, cap: brass)
            }
            transformer(amp, at: 0, bottom: 0.93, width: 1.04, height: 0.84, cap: brass)
            box(amp, black, 1.14, 0.54, 0.75, 0, 1.19, 0.09, bevel: 0.076)
            valves(amp, positions: [-1.02, 1.02], radius: 0.304, height: 1.04, bottom: 0.93, z: 0.86, socket: brass)
            inscription(amp, "3 0 0 B   •   S E T", brass, 0, 0.54, 1.605, scale: 0.015)
        case .headroom:
            amp = amplifierBase(x: 2.91, z: -0.36, width: 4.45, depth: 3.1)
            let navy = SCNMaterial()
            finish(navy, NSColor(red: 0.07, green: 0.13, blue: 0.25, alpha: 1), metal: 0.48, roughness: 0.23)
            RoomFinish.enamel.apply(navy)
            box(amp, navy, 4.45, 0.69, 3.1, 0, 0.525, 0, bevel: 0.055)
            box(amp, steel, 1.26, 0.604, 0.066, 0, 0.525, 1.56, bevel: 0.032)
            box(amp, black, 1.21, 0.566, 0.034, 0, 0.525, 1.59)
            let meter = SCNMaterial()
            meter.lightingModel = .constant
            meter.diffuse.contents = AnalogScale.face
            meter.diffuse.intensity = state.glowing ? 1.05 : 0.36
            part(amp, SCNPlane(width: 1.15, height: 0.49), meter, 0, 0.525, 1.612)
            let needle = SCNNode()
            needle.position = SCNVector3(0, 0.301, 1.628)
            amp.addChildNode(needle)
            illumination.needle = needle
            let pointer = SCNMaterial()
            pointer.lightingModel = .constant
            pointer.diffuse.contents = NSColor(white: 0.04, alpha: 1)
            box(needle, pointer, 0.021, 0.405, 0.007, 0, 0.2025, 0, bevel: 0.002)
            drum(amp, pointer, 0.056, 0.018, 0, 0.309, 1.634).eulerAngles.x = .pi / 2
            let window = SCNMaterial()
            window.lightingModel = .constant
            window.diffuse.contents = NSColor(white: 0.64, alpha: 1)
            window.transparency = 0.06
            window.writesToDepthBuffer = false
            part(amp, SCNPlane(width: 1.16, height: 0.50), window, 0, 0.525, 1.65)
            box(amp, steel, 4.33, 0.013, 3.01, 0, 0.876, 0)
            box(amp, navy, 4.30, 0.02, 2.98, 0, 0.888, 0)
            for side: CGFloat in [-1, 1] {
                for y: CGFloat in [0.29, 0.76] { fastener(amp, steel, side * 2.08, y, 1.562) }
                dial(amp, steel, side * 1.25, 0.525, 1.56, radius: 0.24)
                box(amp, navy, 1.0, 0.74, 1.16, side * 1.36, 1.24, -0.73, bevel: 0.1)
            }
            box(amp, navy, 1.53, 1.05, 1.29, 0, 1.395, -0.73, bevel: 0.13)
            valves(amp, positions: [-1.24, -0.41, 0.41, 1.24], radius: 0.228, height: 0.94,
                   bottom: 0.87, z: 0.79, socket: steel)
        case .velvet:
            amp = amplifierBase(x: 2.91, z: -0.36, width: 3.95, depth: 2.54)
            let lacquer = SCNMaterial()
            finish(lacquer, NSColor(red: 0.49, green: 0.04, blue: 0.085, alpha: 1), metal: 0.19, roughness: 0.21)
            RoomFinish.enamel.apply(lacquer)
            box(amp, lacquer, 3.95, 0.8, 2.54, 0, 0.58, 0, bevel: 0.15)
            let ivory = SCNMaterial()
            finish(ivory, NSColor(red: 0.98, green: 0.84, blue: 0.61, alpha: 1), metal: 0.24, roughness: 0.32)
            RoomFinish.satin.apply(ivory)
            box(amp, ivory, 3.5, 0.58, 0.056, 0, 0.58, 1.27, bevel: 0.026)
            for x: CGFloat in [-0.82, 0, 0.82] {
                dial(amp, black, x, 0.58, 1.3, radius: 0.157)
            }
            for x: CGFloat in [-1.64, 1.64] {
                for y: CGFloat in [0.38, 0.78] { fastener(amp, steel, x, y, 1.3) }
            }
            box(amp, lacquer, 1.27, 0.89, 1.22, 0, 1.425, -0.48, bevel: 0.155)
            valves(amp, positions: [-1.16, 1.16], radius: 0.184, height: 0.81,
                   bottom: 0.98, z: 0.51, socket: black)
        case .pushPull:
            amp = amplifierBase(x: 2.91, z: -0.36, width: 4.48, depth: 3.32)
            let mirror = SCNMaterial()
            finish(mirror, NSColor(white: 0.86, alpha: 1), metal: 0.93, roughness: 0.15)
            box(amp, mirror, 4.48, 0.61, 3.32, 0, 0.485, 0, bevel: 0.055)
            let fascia = sample("push-pull", rect: CGRect(x: 193, y: 264, width: 859, height: 109),
                                metal: 0.51, roughness: 0.22)
            box(amp, fascia, 4.22, 0.535, 0.018, 0, 0.486, 1.661)
            box(amp, black, 2.46, 0.157, 0.026, 0, 0.49, 1.675)
            inscription(amp, "K T 8 8    P U S H   P U L L", steel, 0, 0.49, 1.692, scale: 0.011)
            for side: CGFloat in [-1, 1] {
                fastener(amp, steel, side * 1.17, 0.49, 1.694)
                for y: CGFloat in [0.296, 0.66] {
                    fastener(amp, steel, side * 1.935, y, 1.677)
                }
            }
            box(amp, black, 3.97, 0.024, 3.18, 0, 0.795, 0)
            for x: CGFloat in [-1.31, 0, 1.31] {
                transformer(amp, at: x, bottom: 0.81, width: x == 0 ? 1.22 : 1.09, height: 0.96, cap: steel)
            }
            valves(amp, positions: [-1.2, -0.403, 0.403, 1.2], radius: 0.224, height: 0.9,
                   bottom: 0.81, z: 0.87, socket: mirror)
        case .chime:
            amp = amplifierBase(x: 2.91, z: -0.36, width: 4.32, depth: 2.52)
            let leather = SCNMaterial()
            finish(leather, NSColor(red: 0.21, green: 0.115, blue: 0.075, alpha: 1), metal: 0.04, roughness: 0.65)
            RoomFinish.weave.apply(leather, repeatX: 1.4, repeatY: 1)
            leather.diffuse.contents = photo("powder")
            leather.shaderModifiers = [.surface: """
                _surface.diffuse.rgb *= float3(1.5, 0.66, 0.3);
                """]
            let cloth = sample("chime", rect: CGRect(x: 238, y: 255, width: 778, height: 98),
                               metal: 0, roughness: 0.95)
            RoomFinish.weave.apply(cloth, repeatX: 2, repeatY: 0.28)
            box(amp, leather, 4.32, 0.79, 2.52, 0, 0.575, 0, bevel: 0.11)
            box(amp, brass, 3.99, 0.59, 0.036, 0, 0.585, 1.25)
            box(amp, cloth, 3.95, 0.55, 0.036, 0, 0.585, 1.27)
            box(amp, black, 3.94, 1.02, 0.18, 0, 1.37, -1.15)
            box(amp, black, 3.76, 0.08, 2.38, 0, 0.973, 0)
            for x: CGFloat in [-1.04, 1.04] {
                box(amp, brass, 0.13, 0.045, 0.43, x, 2.01, -0.15)
                box(amp, black, 0.084, 0.185, 0.17, x, 2.095, -0.15)
            }
            box(amp, leather, 2.17, 0.134, 0.22, 0, 2.175, -0.15, bevel: 0.065)
            box(amp, leather, 4.32, 0.245, 2.52, 0, 1.88, 0, bevel: 0.1)
            for side: CGFloat in [-1, 1] {
                box(amp, leather, 0.345, 1.18, 2.52, side * 1.988, 1.32, 0, bevel: 0.078)
                box(amp, brass, 0.018, 0.79, 0.022, side * 1.803, 1.366, 1.214)
                for y: CGFloat in [0.337, 1.767] {
                    fastener(amp, brass, side * 1.966, y, 1.296)
                }
            }
            for y: CGFloat in [0.978, 1.758] {
                box(amp, brass, 3.62, 0.018, 0.026, 0, y, 1.214)
            }
            valves(amp, positions: [-0.99, -0.33, 0.33, 0.99], radius: 0.13, height: 0.555,
                   bottom: 1.009, z: 0.99, socket: steel)
        }
    }

    private func fastener(_ amp: SCNNode, _ material: SCNMaterial, _ x: CGFloat, _ y: CGFloat, _ z: CGFloat) {
        drum(amp, material, 0.043, 0.025, x, y, z).eulerAngles.x = .pi / 2
        box(amp, black, 0.055, 0.009, 0.005, x, y, z + 0.014, bevel: 0.002)
    }

    private func transformer(_ amp: SCNNode, at x: CGFloat, bottom: CGFloat, width: CGFloat,
                             height: CGFloat, cap: SCNMaterial) {
        box(amp, black, width, height, 1.23, x, bottom + height / 2, -0.79, bevel: 0.089)
        for side: CGFloat in [-1, 1] {
            for z: CGFloat in [-1.26, -0.32] {
                drum(amp, cap, 0.042, 0.029, x + side * (width / 2 - 0.123), bottom + height, z)
            }
        }
    }

    // Revolve a longitudinal profile to keep each tube's shoulder and glass tip distinct.
    private func envelope(radius: CGFloat, height: CGFloat) -> SCNGeometry {
        let profile: [(CGFloat, CGFloat)]
        switch state.model {
        case .singleEnded:
            profile = [(0,0.57),(0.08,0.66),(0.32,0.72),(0.53,0.87),(0.68,1),(0.75,0.99),
                       (0.81,0.91),(0.86,0.72),(0.89,0.42),(0.9,0.21),(0.94,0.13),(0.99,0.09),(1,0)]
        case .pushPull, .headroom:
            profile = [(0,0.85),(0.045,0.96),(0.11,1),(0.83,1),(0.89,0.96),(0.94,0.8),(0.98,0.49),(1,0)]
        case .chime, .velvet:
            profile = [(0,0.82),(0.07,1),(0.76,1),(0.81,0.94),(0.85,0.7),(0.88,0.24),(0.97,0.14),(1,0)]
        }
        let steps = 80
        var points = [SCNVector3]()
        var normals = [SCNVector3]()
        var indices = [Int32]()
        for (row, pair) in profile.enumerated() {
            let before = profile[max(0, row - 1)]
            let after = profile[min(profile.count - 1, row + 1)]
            let slope = (after.1 - before.1) * radius / ((after.0 - before.0) * height)
            let length = hypot(1, slope)
            for i in 0..<steps {
                let angle = CGFloat(i) * 2 * .pi / CGFloat(steps)
                let x = cos(angle), z = sin(angle)
                points.append(SCNVector3(x * radius * pair.1, height * pair.0, z * radius * pair.1))
                normals.append(SCNVector3(x / length, -slope / length, z / length))
                if row > 0 {
                    let a = Int32((row - 1) * steps + i)
                    let b = Int32((row - 1) * steps + (i + 1) % steps)
                    let stride = Int32(steps)
                    indices += [a, a + stride, b, b, a + stride, b + stride]
                }
            }
        }
        return SCNGeometry(sources: [SCNGeometrySource(vertices: points), SCNGeometrySource(normals: normals)],
                           elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
    }

    private func valves(_ base: SCNNode, positions: [CGFloat], radius r: CGFloat, height h: CGFloat,
                        bottom: CGFloat, z: CGFloat, socket: SCNMaterial) {
        let amp = SCNNode()
        let socketHeight: CGFloat = state.model == .chime ? 0.046 : 0.119
        amp.position = SCNVector3(0, bottom + socketHeight - 0.96, z - 0.67)
        base.addChildNode(amp)
        let glass = SCNMaterial()
        finish(glass, NSColor(white: 0.77, alpha: 1), metal: 0.35, roughness: 0.12)
        glass.transparencyMode = .dualLayer
        glass.blendMode = .alpha
        glass.transparency = 0.41
        glass.diffuse.contents = NSColor(white: 0.26, alpha: 0.85)
        glass.fresnelExponent = 2.4
        glass.writesToDepthBuffer = false
        glass.shaderModifiers = [.fragment: """
            float rim = pow(1.0 - saturate(abs(dot(_surface.normal, _surface.view))), 2.8);
            float3 reflection = reflect(-_surface.view, _surface.normal);
            float strip = pow(saturate(1.0 - abs(reflection.x + 0.73)), 36.0);
            float window = pow(saturate(1.0 - abs(reflection.x - 0.54)), 14.0);
            _output.color.rgb += float3(0.95, 0.91, 0.84) * (rim * 0.62 + strip * 0.75 + window * 0.32);
            """]

        let glow = SCNMaterial()
        glow.lightingModel = .constant
        glow.diffuse.contents = NSColor.white
        glow.blendMode = .add
        glow.writesToDepthBuffer = false
        glow.shaderModifiers = [.fragment: """
            float2 delta = (_surface.diffuseTexcoord - 0.5) * 2.0;
            float d = dot(delta, delta);
            _output.color.rgb *= float3(1.0,0.19,0.022) * (0.55*exp(-5.0*d)+0.6*exp(-26.0*d));
            """]
        let bulb = envelope(radius: r, height: h)
        for x in positions {
            let filament = SCNMaterial()
            filament.diffuse.contents = NSColor.darkGray
            filament.emission.contents = NSColor(red: 1, green: 0.41, blue: 0.075, alpha: 1)
            let halo = part(amp, SCNPlane(width: r * 4, height: h * 1.5), glow, x, 0.96+h*0.36, 0.67+r)
            halo.constraints = [SCNBillboardConstraint()]
            halo.castsShadow = false
            halo.renderingOrder = 15
            let spill = SCNNode()
            spill.position = SCNVector3(x, 0.96 + h * 0.16, 0.67 + r)
            let light = SCNLight()
            light.type = .omni
            light.color = NSColor(red: 1, green: 0.39, blue: 0.09, alpha: 1)
            light.attenuationStartDistance = 0.08
            light.attenuationEndDistance = 0.85
            spill.light = light
            amp.addChildNode(spill)
            illumination.tubes.append((filament, halo, light))
            drum(amp, black, r + 0.043, 0.022, x, 0.96 - socketHeight, 0.67)
            drum(amp, socket, r * 0.92, socketHeight, x, 0.96 - socketHeight / 2, 0.67)
            part(amp, bulb, glass, x, 0.96, 0.67).renderingOrder = 10
            drum(amp, steel, r * 0.18, 0.04, x, 0.96 + h * 0.86, 0.67)
            let getter = SCNTorus(ringRadius: r * 0.48, pipeRadius: 0.011)
            part(amp, getter, steel, x, 0.96 + h * 0.84, 0.67)
            for index in 0..<7 {
                let winding = SCNTorus(ringRadius: r * 0.62, pipeRadius: 0.006)
                winding.ringSegmentCount = 24
                winding.pipeSegmentCount = 5
                part(amp, winding, black, x, 1.01 + h * (0.19 + CGFloat(index) * 0.062), 0.67)
            }
            for wire in 0..<8 {
                let angle = CGFloat(wire) * .pi / 4
                drum(amp, steel, 0.007, h * 0.7, x + r * 0.75 * cos(angle), 0.96 + h * 0.42,
                     0.67 + r * 0.75 * sin(angle))
            }
            for side: CGFloat in [-1, 1] {
                box(amp, black, r * 0.54, h * 0.61, r, x + side * r * 0.44, 0.98 + h * 0.4, 0.67)
                drum(amp, filament, 0.013, h * 0.69, x + side * r * 0.16, 0.99 + h * 0.4, 0.67 + r * 0.58)
            }
            for level: CGFloat in [0.12, 0.69] {
                drum(amp, steel, r * 0.68, 0.014, x, 0.99 + h * level, 0.67)
            }
        }
    }
}
