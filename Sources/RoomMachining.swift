import SceneKit
import simd

enum RoomMachining {
    // Sweep a round section along the centre line. Transport the frame between
    // samples so bends, including inflection points, have continuous highlights.
    static func tube(_ path: [SIMD3<Float>], radius: Float, sides: Int = 12) -> SCNGeometry {
        var points = [SCNVector3]()
        var normals = [SCNVector3]()
        var uv = [CGPoint]()
        var indices = [Int32]()
        var axis = SIMD3<Float>(0, 1, 0)
        for i in path.indices {
            let tangent = simd_normalize(path[min(path.count-1, i+1)] - path[max(0, i-1)])
            if abs(simd_dot(tangent, axis)) > 0.999 {
                axis = abs(tangent.x) < 0.8 ? [1,0,0] : [0,0,1]
            }
            let across = simd_normalize(simd_cross(tangent, axis))
            axis = simd_cross(across, tangent)
            for j in 0...sides {
                let angle = 2 * Float.pi * Float(j) / Float(sides)
                let n = axis * cos(angle) + across * sin(angle)
                let p = path[i] + radius * n
                points.append(SCNVector3(p))
                normals.append(SCNVector3(n))
                uv.append(CGPoint(x: Double(j)/Double(sides), y: Double(i)/Double(path.count-1)))
                if i > 0 && j > 0 {
                    let d = Int32(points.count-1), b = d - Int32(sides+1)
                    indices += [b-1, b, d, b-1, d, d-1]
                }
            }
        }
        return SCNGeometry(sources: [.init(vertices: points), .init(normals: normals), .init(textureCoordinates: uv)],
                           elements: [.init(indices: indices, primitiveType: .triangles)])
    }

    // Axial flutes cut around a control, with a narrow polished bevel at either end.
    static func grip(radius: CGFloat, length: CGFloat, teeth: Int) -> SCNGeometry {
        #if os(iOS)
        let outline = UIBezierPath()
        #else
        let outline = NSBezierPath()
        #endif
        for i in 0..<(teeth*2) {
            let angle = CGFloat(i) * .pi / CGFloat(teeth)
            let r = radius * (i.isMultiple(of: 2) ? 1 : 0.956)
            let p = CGPoint(x: r*cos(angle), y: r*sin(angle))
            if i == 0 { outline.move(to: p) }
            else {
                #if os(iOS)
                outline.addLine(to: p)
                #else
                outline.line(to: p)
                #endif
            }
        }
        outline.close()
        let body = SCNShape(path: outline, extrusionDepth: length)
        body.chamferRadius = 0.002
        return body
    }
}
