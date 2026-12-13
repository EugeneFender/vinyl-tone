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
        print("Cover transitions, print proportions and platter continuity passed")
    }
}
