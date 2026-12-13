// swiftc Sources/RoomMachining.swift Tests/RoomMachiningTests.swift -o /tmp/room-tests
import SceneKit
import simd

@main
struct RoomMachiningTests {
    static func main() {
        let path: [SIMD3<Float>] = [[0,0,0], [0.1,0,1], [0,0,2], [-0.1,0,3], [0,0,4]]
        let sides = 16
        let tube = RoomMachining.tube(path, radius: 0.05, sides: sides)
        precondition(tube.elements.first?.primitiveCount == 2 * (path.count-1) * sides)
        for semantic in [SCNGeometrySource.Semantic.vertex, .normal] {
            let source = tube.sources(for: semantic)[0]
            precondition(source.vectorCount == path.count * (sides+1))
            source.data.withUnsafeBytes { raw in
                func vector(_ i: Int) -> SIMD3<Float> {
                    let offset = source.dataOffset + i * source.dataStride
                    func component(_ j: Int) -> Float {
                        let index = offset + j * source.bytesPerComponent
                        if source.bytesPerComponent == 8 {
                            return Float(raw.loadUnaligned(fromByteOffset: index, as: Double.self))
                        }
                        return raw.loadUnaligned(fromByteOffset: index, as: Float.self)
                    }
                    return SIMD3(component(0), component(1), component(2))
                }
                for i in path.indices {
                    let start = i * (sides+1)
                    precondition(simd_distance(vector(start), vector(start+sides)) < 1e-5)
                    for j in 0...sides {
                        let v = vector(start+j)
                        let error = semantic == .normal ? simd_length(v)-1 : simd_distance(v, path[i])-0.05
                        precondition(abs(error) < 1e-5)
                    }
                }
            }
        }
        print("Sweep radius, seam, normals and triangle count passed")
    }
}
