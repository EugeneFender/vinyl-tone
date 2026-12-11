import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let size = 1024
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                        space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
let center = CGPoint(x: 512, y: 512)

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: r, green: g, blue: b, alpha: alpha)
}

func disc(_ radius: CGFloat) -> CGRect {
    CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius)
}

func gradient(_ colors: [CGColor], from: CGPoint, to: CGPoint) {
    let ramp = CGGradient(colorsSpace: colorSpace, colors: colors as CFArray, locations: nil)!
    context.drawLinearGradient(ramp, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

let tile = CGPath(roundedRect: CGRect(x: 92, y: 92, width: 840, height: 840),
                  cornerWidth: 190, cornerHeight: 190, transform: nil)
context.setShadow(offset: CGSize(width: 0, height: -12), blur: 22, color: color(0, 0, 0, 0.32))
context.addPath(tile)
context.setFillColor(color(0.14, 0.12, 0.11))
context.fillPath()
context.setShadow(offset: .zero, blur: 0)
context.saveGState()
context.addPath(tile)
context.clip()
gradient([color(0.28, 0.19, 0.14), color(0.10, 0.11, 0.13), color(0.063, 0.071, 0.083)],
         from: CGPoint(x: 155, y: 912), to: CGPoint(x: 825, y: 118))
context.setFillColor(color(0, 0, 0, 0.4))
context.fillEllipse(in: disc(318).offsetBy(dx: 0, dy: -14))
context.saveGState()
context.addEllipse(in: disc(321))
context.clip()
gradient([color(0.23, 0.20, 0.18), color(0.045, 0.049, 0.058), color(0.29, 0.23, 0.19),
          color(0.055, 0.059, 0.068)], from: CGPoint(x: 148, y: 870), to: CGPoint(x: 790, y: 245))
context.restoreGState()
context.setLineWidth(2)
context.setStrokeColor(color(0.9, 0.7, 0.5, 0.46))
context.strokeEllipse(in: disc(320))
for index in 0..<34 {
    context.setStrokeColor(color(0.92, 0.86, 0.79, index.isMultiple(of: 5) ? 0.21 : 0.10))
    context.setLineWidth(index.isMultiple(of: 5) ? 2 : 1.3)
    context.strokeEllipse(in: disc(309 - CGFloat(index) * 5.8))
}
context.saveGState()
context.addEllipse(in: disc(114))
context.clip()
gradient([color(0.99, 0.73, 0.43), color(0.82, 0.46, 0.24), color(0.66, 0.28, 0.12)],
         from: CGPoint(x: 460, y: 626), to: CGPoint(x: 576, y: 387))
context.restoreGState()
context.setStrokeColor(color(0.22, 0.08, 0.03, 0.45))
context.setLineWidth(2)
context.strokeEllipse(in: disc(101))
context.setFillColor(color(0.22, 0.10, 0.043))
context.fillEllipse(in: disc(11))
context.setStrokeColor(color(0.22, 0.08, 0.03, 0.52))
for i in 0..<3 {
    let y = 472 - CGFloat(i) * 10
    let length = i == 2 ? 26.0 : 58.0
    context.move(to: CGPoint(x: center.x - length / 2, y: y))
    context.addLine(to: CGPoint(x: center.x + length / 2, y: y))
}
context.strokePath()
context.restoreGState()
context.addPath(tile)
context.setLineWidth(2)
context.setStrokeColor(color(1, 0.89, 0.75, 0.21))
context.strokePath()

let image = context.makeImage()!

func bigEndian(_ value: Int) -> Data {
    var integer = UInt32(value).bigEndian
    return withUnsafeBytes(of: &integer) { Data($0) }
}

let representations = [("icp4", 16), ("icp5", 32), ("icp6", 64), ("ic07", 128),
                       ("ic08", 256), ("ic09", 512), ("ic10", 1024),
                       ("ic11", 32), ("ic12", 64), ("ic13", 256), ("ic14", 512)]
var payload = Data()
for (type, dimension) in representations {
    let scaled = CGContext(data: nil, width: dimension, height: dimension, bitsPerComponent: 8,
                           bytesPerRow: 0, space: colorSpace,
                           bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    scaled.interpolationQuality = .high
    scaled.draw(image, in: CGRect(x: 0, y: 0, width: dimension, height: dimension))
    let png = NSMutableData()
    let encoder = CGImageDestinationCreateWithData(png, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(encoder, scaled.makeImage()!, nil)
    guard CGImageDestinationFinalize(encoder) else { exit(1) }
    payload.append(contentsOf: type.utf8)
    payload.append(bigEndian(png.length + 8))
    payload.append(png as Data)
}
var icon = Data("icns".utf8)
icon.append(bigEndian(payload.count + 8))
icon.append(payload)
try icon.write(to: URL(fileURLWithPath: CommandLine.arguments[1]), options: .atomic)
