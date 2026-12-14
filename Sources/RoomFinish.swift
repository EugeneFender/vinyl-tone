import SceneKit

// Tileable detail independent of the albedo image. Reuse maps across room rebuilds.
@MainActor
enum RoomFinish {
    case satin, grain, enamel, weave
    private static var cache: [Self: (CGImage, CGImage)] = [:]

    func apply(_ material: SCNMaterial, repeatX: CGFloat = 1, repeatY: CGFloat = 1) {
        guard let pair = Self.cache[self] ?? maps() else { return }
        Self.cache[self] = pair
        material.normal.contents = pair.0
        material.roughness.contents = pair.1
        for property in [material.normal, material.roughness] {
            property.wrapS = .repeat
            property.wrapT = .repeat
            property.contentsTransform = SCNMatrix4MakeScale(RoomScalar(repeatX), RoomScalar(repeatY), 1)
            property.mipFilter = .linear
            property.maxAnisotropy = 8
        }
    }

    private func maps() -> (CGImage, CGImage)? {
        let n = 512
        var seed: UInt32 = 5173
        func noise() -> Float {
            seed = 1664525 &* seed &+ 1013904223
            return Float(seed >> 8) / 16777216 - 0.5
        }
        let strength: Float
        let matte: Float
        switch self {
        case .satin: (strength, matte) = (0.115, 0.31)
        case .grain: (strength, matte) = (0.068, 0.43)
        case .enamel: (strength, matte) = (0.033, 0.29)
        case .weave: (strength, matte) = (0.38, 0.77)
        }
        var field = [Float](repeating: 0, count: n*n)
        for y in 0..<n {
            let row = noise()
            for x in 0..<n {
                let i = y*n+x
                switch self {
                case .satin: field[i] = row + 0.35 * noise()
                case .grain: field[i] = row * 0.3 + noise() + (x == 0 ? 0 : field[i-1]*0.7)
                case .enamel: field[i] = noise()
                case .weave:
                    let thread = (x/8 + y/8).isMultiple(of: 2) ? x : y
                    field[i] = sin(Float(thread % 8) * .pi / 8) + 0.18 * noise()
                }
            }
        }
        func bitmap() -> CGContext? {
            CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n*4,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        }
        guard let normal = bitmap(), let rough = bitmap(),
              let a = normal.data?.assumingMemoryBound(to: UInt8.self),
              let b = rough.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        for i in field.indices {
            let dx = field[i] - field[i % n == 0 ? i+n-1 : i-1]
            let dy = field[i] - field[(i+n*n-n) % (n*n)]
            a[4*i] = UInt8(clamping: Int(128 + dx * strength * 127))
            a[4*i+1] = UInt8(clamping: Int(128 + dy * strength * 127))
            a[4*i+2] = 255
            let value = UInt8(clamping: Int(255 * (matte + 0.17 * field[i])))
            b[4*i] = value
            b[4*i+1] = value
            b[4*i+2] = value
        }
        guard let relief = normal.makeImage(), let sheen = rough.makeImage() else { return nil }
        return (relief, sheen)
    }
}
