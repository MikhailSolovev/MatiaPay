import CoreGraphics
import CoreText
import Foundation
import ImageIO

/// Test pictures drawn in memory: no file is bundled.
enum Pictures {
  static func context(_ width: Int, _ height: Int) -> CGContext {
    CGContext(
      data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
  }

  /// Every pixel random: the worst case for JPEG, no camera frame compresses worse.
  static func noise(_ width: Int, _ height: Int) -> CGImage {
    let context = context(width, height)
    var generator = SystemRandomNumberGenerator()
    let pixels = context.data!.bindMemory(to: UInt32.self, capacity: width * height)
    for i in 0..<width * height { pixels[i] = UInt32.random(in: 0...UInt32.max, using: &generator) | 0xFF00_0000 }
    return context.makeImage()!
  }

  /// A plain picture with soft shapes, about as busy as a face in front of a wall.
  static func scene(_ width: Int, _ height: Int) -> CGImage {
    let context = context(width, height)
    let colours = [CGColor(red: 0.75, green: 0.72, blue: 0.68, alpha: 1), CGColor(red: 0.45, green: 0.4, blue: 0.38, alpha: 1)] as CFArray
    let gradient = CGGradient(colorsSpace: nil, colors: colours, locations: nil)!
    context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: width, y: height), options: [])
    context.setFillColor(CGColor(red: 0.86, green: 0.67, blue: 0.56, alpha: 1))
    context.fillEllipse(in: CGRect(x: width / 3, y: height / 3, width: width / 3, height: height / 3))
    return context.makeImage()!
  }

  /// A photographed page: grey table, white page with ordinary print, a photo box, and the zone at its foot.
  /// The picture is `width` x `height`; the page takes 92% of the width, as inside the guide of screen c03.
  static func document(mrz: [String], width: Int = 1080, height: Int = 1920, font: String = "Courier New") -> CGImage {
    let context = context(width, height)
    context.setFillColor(CGColor(gray: 0.35, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))

    let pageWidth = Double(width) * 0.92
    let page = CGRect(x: Double(width) * 0.04, y: Double(height) * 0.45, width: pageWidth, height: pageWidth * 0.7)
    context.setFillColor(CGColor(gray: 0.96, alpha: 1))
    context.fill(page)
    context.setFillColor(CGColor(gray: 0.7, alpha: 1))
    context.fill(CGRect(x: page.minX + 30, y: page.maxY - 330, width: 220, height: 280))

    func draw(_ text: String, size: Double, x: Double, y: Double, font name: String = "Helvetica") {
      let attributes = [kCTFontAttributeName: CTFontCreateWithName(name as CFString, size, nil), kCTForegroundColorAttributeName: CGColor(gray: 0.1, alpha: 1)] as CFDictionary
      let line = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, text as CFString, attributes))
      context.textPosition = CGPoint(x: x, y: y)
      CTLineDraw(line, context)
    }
    draw("PASSPORT / PASSEPORT    UTOPIA", size: 30, x: page.minX + 290, y: page.maxY - 70)
    draw("ERIKSSON", size: 30, x: page.minX + 290, y: page.maxY - 130)
    draw("ANNA MARIA", size: 30, x: page.minX + 290, y: page.maxY - 180)
    draw("12 AUG/AOUT 74      F      ZENITH", size: 26, x: page.minX + 290, y: page.maxY - 230)

    // A zone of 44 characters across 88% of the page: about 21 px per character at 1080 px, 3.2 mm type.
    let longest = Double(mrz.map(\.count).max() ?? 44)
    let size = pageWidth * 0.88 / longest / 0.6
    for (i, line) in mrz.reversed().enumerated() {
      draw(line, size: size, x: page.minX + pageWidth * 0.06, y: page.minY + 40 + Double(i) * size * 1.25, font: font)
    }
    return context.makeImage()!
  }

  static func load(_ path: String) -> CGImage? {
    CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
  }

  static func size(ofJPEG data: Data) -> CGSize? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
    return CGSize(width: image.width, height: image.height)
  }
}
