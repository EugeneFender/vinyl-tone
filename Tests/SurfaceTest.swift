import Foundation

@main
struct SurfaceTest {
    static func main() {
        func samples(_ noise: Float, _ tube: UInt32, _ profile: Int32 = 1) -> [Float] {
            var generator = Surface(seed: 42)
            var output = [Float](repeating: 0, count: 192000)
            generator.render(&output, noise: noise, amount: 1, profile: profile, tube: tube, drive: 1)
            precondition(output.allSatisfy { $0.isFinite && abs($0) < 0.25 })
            return output
        }
        precondition(samples(0, 0).allSatisfy { $0 == 0 })
        let record = samples(1, 0)
        precondition(record != samples(1, 0, 2) && record != samples(1, 0, 0))
        precondition(record[960..<1100].contains { abs($0) > 0.03 })
        let lamps = (1...5).map { samples(0, UInt32($0)) }
        for (index, lamp) in lamps.enumerated() {
            precondition(!lamps.prefix(index).contains(lamp))
            precondition(lamp.suffix(9600).contains { abs($0) > 0.001 })
        }
        print("Surface and five tube models passed")
    }
}
