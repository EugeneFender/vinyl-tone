import ImageIO
import SwiftUI

enum SurfaceMaterial: String, CaseIterable {
    case walnut, brushed, anodized, porcelain, powder

    static func plinth(for skin: StudioSkin) -> Self {
        switch skin {
        case .studio: .powder
        case .graphite: .anodized
        case .porcelain: .porcelain
        case .chrome: .brushed
        case .walnut: .walnut
        }
    }

    private static let images: [Self: Image] = Dictionary(uniqueKeysWithValues: allCases.compactMap { material in
        guard let url = Bundle.main.url(forResource: material.rawValue, withExtension: "jpg", subdirectory: "Materials"),
              let image = AssetPhoto.load(url) else { return nil }
        return (material, image)
    })

    func draw(in context: GraphicsContext, bounds: CGRect, clip: Path, opacity: Double,
              blend: GraphicsContext.BlendMode = .normal, repeats: Int = 1) {
        guard let image = Self.images[self], bounds.width > 0, bounds.height > 0 else { return }

        var surface = context
        surface.clip(to: clip)
        surface.opacity *= opacity
        surface.blendMode = blend
        let width = bounds.width / Double(repeats)
        for index in 0..<repeats {
            let tile = CGRect(x: bounds.minX + Double(index) * width, y: bounds.minY, width: width, height: bounds.height)
            surface.draw(image, in: tile)
        }
    }
}

enum AssetPhoto {
    static func load(_ url: URL) -> Image? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        else { return nil }

        return Image(decorative: image, scale: 1)
    }
}

func machinedScrew(in context: GraphicsContext, at center: CGPoint, radius: CGFloat, angle: Angle = .degrees(-26)) {
    var screw = context
    screw.translateBy(x: center.x, y: center.y)
    screw.rotate(by: angle)
    let seat = Path(ellipseIn: CGRect(x: -radius - 1, y: -radius - 0.3, width: 2 * radius + 2, height: 2 * radius + 2))
    let face = Path(ellipseIn: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2))
    screw.fill(seat, with: .color(.black.opacity(0.63)))
    screw.fill(face, with: .linearGradient(Gradient(colors: [Color(rgb: 0xc5cac8), Color(rgb: 0x575c57), Color(rgb: 0x222826)]),
                                           startPoint: CGPoint(x: 0, y: -radius), endPoint: CGPoint(x: 0, y: radius)))
    screw.stroke(face, with: .color(.white.opacity(0.26)), lineWidth: 0.35)
    let slot = Path(roundedRect: CGRect(x: -radius * 0.68, y: -radius * 0.12, width: radius * 1.36, height: radius * 0.24),
                    cornerRadius: 0.35)
    screw.fill(slot, with: .color(.black.opacity(0.78)))
    screw.stroke(slot.offsetBy(dx: 0, dy: radius * 0.09), with: .color(.white.opacity(0.38)), lineWidth: 0.32)
}
