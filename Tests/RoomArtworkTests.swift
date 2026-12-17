import AppKit
import SceneKit

// Run in a macOS graphical session with the application sources except VinylToneApp.swift.
@main struct RoomArtworkTests {
    @MainActor static func main() {
        NSApplication.shared.setActivationPolicy(.prohibited)
        func cover(width: Int, height: Int) -> CGImage {
            let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                    bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            return context.makeImage()!
        }
        let square = cover(width: 256, height: 256)
        let wide = cover(width: 640, height: 360)
        let portrait = cover(width: 300, height: 450)
        let room = RoomView(frame: NSRect(x: 0, y: 0, width: 1440, height: 900))
        func show(_ image: CGImage?) {
            room.configure(ListeningRoom(skin: .walnut, model: .headroom, pressing: .picture,
                                         artwork: image, spinning: true, glowing: true), animate: true)
        }
        show(nil)
        let scene = room.scene!
        let platter = scene.rootNode.childNodes { node, _ in node.hasActions }.first!
        show(square)
        let face = scene.rootNode.childNodes { node, _ in
            (node.geometry?.firstMaterial?.diffuse.contents as AnyObject?) === square
        }.first!
        let board = face.geometry as! SCNPlane
        func visible(_ node: SCNNode?) -> Bool {
            guard let node else { return true }
            return !node.isHidden && visible(node.parent)
        }
        for cover in [square, wide, portrait] {
            show(cover)
            precondition(visible(face))
            precondition(abs(board.width/board.height - CGFloat(cover.width)/CGFloat(cover.height)) < 0.001)
            precondition(board.firstMaterial?.diffuse.contents as AnyObject? === cover)
            precondition(room.scene === scene && platter.hasActions)
            show(nil)
            precondition(!visible(face) && board.firstMaterial?.diffuse.contents == nil)
            precondition(room.scene === scene && platter.hasActions)
        }
        let json = #"{"durationMicros":100000000,"elapsedTimeMicros":20000000,"timestampEpochMicros":10000000,"playbackRate":1.5,"playing":true}"#
        let media = try! JSONDecoder().decode(SystemMedia.self, from: Data(json.utf8))
        precondition(media.progress(at: 30, received: 20) == 0.5)
        precondition(media.progress(at: 100, received: 20) == 1)
        let paused = try! JSONDecoder().decode(SystemMedia.self, from: Data(json.replacingOccurrences(of: "true", with: "false").utf8))
        precondition(paused.progress(at: 30, received: 20) == 0.2)
        for skin in StudioSkin.allCases {
            for inches in [7.0, 10, 12] {
                let ratio = inches / 12
                var fraction = 0.0
                let state = ListeningRoom(skin: skin, model: .headroom, pressing: .picture,
                                          artwork: nil, spinning: true, glowing: false,
                                          sizeRatio: ratio, playback: { fraction })
                room.configure(state, animate: true)
                let live = room.scene!
                let linear = skin == .chrome
                let pickup = live.rootNode.childNode(withName: linear ? "linearPickup" : "pivotPickup", recursively: true)!
                for progress in [0.0, 0.5, 1, 0.25] {
                    fraction = progress
                    room.updateArm()
                    let tip = pickup.convertPosition(SCNVector3(0, linear ? -0.14 : -0.28, linear ? 0.194 : 2.654),
                                                     to: linear ? pickup.parent?.parent : pickup.parent)
                    let radius = hypot(tip.x + 0.46, tip.z)
                    precondition(abs(radius - (1.78 - 1.06 * fraction) * ratio) < 0.0001)
                    precondition(abs(tip.y - (linear ? 0.94 : 1.04)) < 0.0001)
                    precondition(room.scene === live)
                }
            }
        }
        print("Stylus tracking, seeks, system timestamps and all deck sizes passed")
        print("Cover transitions, print proportions and platter continuity passed")
    }
}
