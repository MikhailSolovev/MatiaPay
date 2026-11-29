import AVFoundation
import AppKit
import CoreImage

// Renders the demo video: the raw iPhone screen recording, cut and captioned on a 1920 × 1080 canvas.
// Silent, H.264, 30 fps. Uses only what macOS ships (AVFoundation, Core Graphics, Core Image).
//
// usage: render FOOTAGE.mp4 FONTS_DIR OUT.mp4            the whole video
//        render FOOTAGE.mp4 FONTS_DIR OUT_DIR T,T,...    JPEG frames at those output seconds, for checking
//
// shortcut: no audio track at all; add a silent one if a player on the stage refuses the file.

// MARK: - Timeline

struct Caption: Equatable { let eyebrow, headline, sub: String }

/// The stopwatch of a payment, in source seconds: the first frame after the Charge tap and the first Paid frame.
struct Stopwatch { let tap, paid: Double }

/// A part of the screen shown enlarged beside the phone, from a given source second.
/// `rect` is in source pixels from the top-left.
struct Zoom { let rect: CGRect; let from: Double }

/// One piece of the recording. `from`/`to` are source seconds, measured on design/demo/footage/full-take.mp4.
struct Segment {
    let from, to: Double
    var speed = 1.0
    var hold = 0.0  // extra seconds on the last frame
    let caption: Caption
    var hidesID = false
    var stopwatch: Stopwatch?
    var zoom: Zoom?

    var length: Double { (to - from) / speed + hold }
}

let coffee = Stopwatch(tap: 33.662, paid: 37.408)
let parking = Stopwatch(tap: 51.050, paid: 53.765)

func caption(_ eyebrow: String, _ headline: String, _ sub: String) -> Caption {
    Caption(eyebrow: eyebrow, headline: headline, sub: sub)
}

let signUp = "1 · SIGN UP ONCE", atCoffee = "2 · COFFEE", shopSide = "3 · THE SHOP'S SIDE"
let atParking = "4 · PARKING", yourSide = "5 · YOUR SIDE"
let scanID = caption(signUp, "Scan your ID", "One person, one account. The document is blurred in this video.")
let typePrice = caption(atCoffee, "The shop types the price", "On its own iPhone, in the same app. No terminal.")
let parkingPrice = caption(atParking, "Parking, €6.00", "Another payment, the same face.")
let bothInApp = caption(yourSide, "Coffee and parking, both in your app", "Every face payment, the moment it happens.")

let segments: [Segment] = [
    // 1. Enrolment. The test-card picker of the JCC stand-in (17.0–19.9 s) is cut.
    Segment(from: 1.50, to: 2.35, hold: 0.65, caption: caption(signUp, "Sign up once", "In the app, on your own phone.")),
    Segment(from: 2.50, to: 5.70, speed: 1.25,
            caption: caption(signUp, "You choose what we keep", "Nothing is collected until you agree.")),
    Segment(from: 5.85, to: 6.15, caption: scanID, hidesID: true),
    Segment(from: 7.00, to: 9.15, caption: scanID, hidesID: true),
    Segment(from: 10.20, to: 14.90, speed: 1.4, caption: caption(signUp, "Take a selfie", "It is matched to your ID photo.")),
    Segment(from: 15.00, to: 16.70, caption: caption(signUp, "Link your card", "We never see the card number.")),
    Segment(from: 20.00, to: 21.60, hold: 1.0, caption: caption(signUp, "Face pay is ready", "Nothing else to set up.")),
    // 2. Coffee: the payment itself runs uncut at real speed, from the Charge tap to Paid.
    Segment(from: 26.00, to: 26.90, caption: typePrice),
    Segment(from: 29.80, to: 31.70, caption: typePrice),
    Segment(from: 33.30, to: 34.25, caption: typePrice, stopwatch: coffee),
    Segment(from: 34.25, to: coffee.paid,
            caption: caption(atCoffee, "Look, and show the sign", "The sign changes every time, so it is really you."),
            stopwatch: coffee),
    Segment(from: coffee.paid, to: 40.60, caption: caption(atCoffee, "Paid.", "No card. No phone. No PIN."), stopwatch: coffee),
    // 3. The merchant's transactions.
    Segment(from: 42.60, to: 43.50, hold: 3.0,
            caption: caption(shopSide, "The shop sees it at once", "Who paid, how much, and that it went through."),
            zoom: Zoom(rect: CGRect(x: 0, y: 462, width: 1170, height: 567), from: 43.05)),
    // 4. Parking.
    Segment(from: 47.90, to: 48.60, caption: parkingPrice),
    Segment(from: 50.80, to: 51.50, caption: parkingPrice, stopwatch: parking),
    Segment(from: 51.50, to: parking.paid,
            caption: caption(atParking, "Look, and show the sign", "A different sign every time."), stopwatch: parking),
    Segment(from: parking.paid, to: 56.60,
            caption: caption(atParking, "Paid.", "Nothing came out of your pocket."), stopwatch: parking),
    // 5. The customer's payments.
    Segment(from: 60.00, to: 60.90, caption: bothInApp),
    Segment(from: 61.00, to: 61.60, hold: 3.8, caption: bothInApp,
            zoom: Zoom(rect: CGRect(x: 0, y: 487, width: 1170, height: 504), from: 61.05)),
]

let titleLength = 4.0, endLength = 5.0, cardFade = 0.4, dissolve = 0.2, captionFade = 0.3
let starts = segments.indices.map { i in segments[..<i].reduce(0) { $0 + $1.length } }
let scenesLength = segments.reduce(0) { $0 + $1.length }
let total = titleLength + scenesLength + endLength
precondition(total <= 60, "the video must fit in one minute, it is \(total) s")

/// When the current value of one caption line first appeared, so a line that stays does not fade in again.
func since(_ line: KeyPath<Caption, String>) -> [Double] {
    var out: [Double] = []
    for i in segments.indices {
        let same = i > 0 && segments[i - 1].caption[keyPath: line] == segments[i].caption[keyPath: line]
        out.append(same ? out[i - 1] : starts[i])
    }
    return out
}
let eyebrowSince = since(\.eyebrow), headlineSince = since(\.headline), subSince = since(\.sub)

// MARK: - Look

let width = 1920, height = 1080, fps = 30
let canvas = CGRect(x: 0, y: 0, width: width, height: height)
let sourceWidth: CGFloat = 1170, sourceHeight: CGFloat = 2532  // the recording, iPhone 13
let screen = CGRect(x: 1223, y: 70, width: 434, height: 434 * sourceHeight / sourceWidth)
let screenRadius: CGFloat = 53, bezel: CGFloat = 14
let textLeft: CGFloat = 140, textWidth: CGFloat = 920

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}
let ink: UInt32 = 0x121416, inkSecondary: UInt32 = 0x62666B, accent: UInt32 = 0xFF5000, accentText: UInt32 = 0xC43C00
let background: UInt32 = 0xF2F5FA, success: UInt32 = 0x15803D

func styled(_ string: String, _ font: String, _ size: CGFloat, _ hex: UInt32, alpha: CGFloat = 1,
            lineHeight: CGFloat? = nil, kern: CGFloat = 0, centered: Bool = false) -> NSAttributedString {
    guard let font = NSFont(name: font, size: size) else { fatalError("font \(font) is not available") }
    let paragraph = NSMutableParagraphStyle()
    if let lineHeight { paragraph.minimumLineHeight = lineHeight; paragraph.maximumLineHeight = lineHeight }
    paragraph.alignment = centered ? .center : .left
    return NSAttributedString(string: string, attributes: [
        .font: font, .foregroundColor: color(hex, alpha), .kern: kern, .paragraphStyle: paragraph,
    ])
}

/// The name as the video writes it. Avenir Next Bold: Poppins has no Greek letters.
func wordmark(_ size: CGFloat, alpha: CGFloat = 1, centered: Bool = false) -> NSAttributedString {
    let mark = NSMutableAttributedString(
        attributedString: styled("Μάτια", "AvenirNext-Bold", size, ink, alpha: alpha, kern: -size * 0.02, centered: centered))
    mark.append(styled("Pay", "AvenirNext-Bold", size, accent, alpha: alpha, kern: -size * 0.02, centered: centered))
    return mark
}

/// Draws text with its top-left corner at (x, y) and returns its height.
@discardableResult
func draw(_ text: NSAttributedString, x: CGFloat, y: CGFloat, width: CGFloat) -> CGFloat {
    let options: NSString.DrawingOptions = [.usesLineFragmentOrigin]
    let size = text.boundingRect(with: CGSize(width: width, height: 10_000), options: options).size
    text.draw(with: CGRect(x: x, y: y, width: width, height: ceil(size.height)), options: options)
    return ceil(size.height)
}

/// The context is flipped to a top-left origin for text, so images need flipping back.
func draw(_ image: CGImage, in rect: CGRect, _ ctx: CGContext) {
    ctx.saveGState()
    ctx.translateBy(x: rect.minX, y: rect.maxY)
    ctx.scaleBy(x: 1, y: -1)
    ctx.draw(image, in: CGRect(origin: .zero, size: rect.size))
    ctx.restoreGState()
}

func rounded(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func ramp(_ t: Double, from start: Double, over length: Double) -> CGFloat {
    CGFloat(min(1, max(0, (t - start) / length)))
}

// MARK: - Frames of the recording

let arguments = CommandLine.arguments
guard arguments.count >= 4 else { fatalError("usage: render FOOTAGE.mp4 FONTS_DIR OUT.mp4 | OUT_DIR T,T,...") }
for file in try FileManager.default.contentsOfDirectory(atPath: arguments[2]) where file.hasSuffix(".ttf") {
    CTFontManagerRegisterFontsForURL(URL(fileURLWithPath: arguments[2]).appendingPathComponent(file) as CFURL, .process, nil)
}

let generator = AVAssetImageGenerator(asset: AVURLAsset(url: URL(fileURLWithPath: arguments[1])))
generator.appliesPreferredTrackTransform = true
generator.requestedTimeToleranceBefore = .zero
generator.requestedTimeToleranceAfter = .zero
generator.maximumSize = CGSize(width: screen.width * 2, height: screen.height * 2)
// No colour management inside Core Image: the white-text key below thresholds the pixel values as they are.
let coreImage = CIContext(options: [.workingColorSpace: NSNull()])
let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

/// The ID-scan screen with the document unreadable. Everything the camera sees is blurred; what stays sharp is
/// the app's own interface: its white labels (keyed by brightness, so nothing of the page behind them shows),
/// the status pill under the scan box (only the table is behind it) and the outline of the box.
/// Rectangles are in source pixels from the top-left, measured on the footage.
func hidingID(_ image: CGImage) -> CGImage {
    let full = CGRect(x: 0, y: 0, width: image.width, height: image.height), scale = full.width / sourceWidth
    func rect(_ x: CGFloat, _ y: CGFloat, _ maxX: CGFloat, _ maxY: CGFloat) -> CGRect {
        CGRect(x: x * scale, y: full.height - maxY * scale, width: (maxX - x) * scale, height: (maxY - y) * scale)
    }
    func mask(_ paths: [CGPath]) -> CIImage {  // white where the paths are (even-odd), black elsewhere
        let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        ctx.setFillColor(gray: 0, alpha: 1)
        ctx.fill(full)
        ctx.setFillColor(gray: 1, alpha: 1)
        paths.forEach(ctx.addPath)
        ctx.fillPath(using: .evenOdd)
        return CIImage(cgImage: ctx.makeImage()!)
    }
    let sharp = CIImage(cgImage: image)
    let blurred = sharp.clampedToExtent().applyingGaussianBlur(sigma: 30 * scale).cropped(to: full)

    // Brightness above ~0.62 becomes white: the labels are white, the dimmed camera picture behind them is not.
    let gain: CGFloat = 6, threshold: CGFloat = 0.62
    let luma = CIVector(x: 0.299 * gain, y: 0.587 * gain, z: 0.114 * gain, w: 0)
    let whiteText = sharp
        .applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": luma, "inputGVector": luma, "inputBVector": luma,
            "inputBiasVector": CIVector(x: -gain * threshold, y: -gain * threshold, z: -gain * threshold, w: 0),
        ])
        .applyingFilter("CIColorClamp")
    let labels = mask([
        CGPath(rect: rect(40, 130, 820, 295), transform: nil),    // close button and the "Scan your ID" pill
        CGPath(rect: rect(105, 370, 1073, 630), transform: nil),  // the instruction
    ])
    let windows = mask([
        CGPath(rect: rect(240, 1455, 930, 1585), transform: nil),  // "Fit the page…" / "Hold still…" / "Checking…"
        rounded(rect(74, 746, 1094, 1390), 58 * scale),            // a band on the scan box outline: outer edge…
        rounded(rect(92, 764, 1076, 1372), 40 * scale),            // …minus its inside
    ]).clampedToExtent().applyingGaussianBlur(sigma: 4 * scale).cropped(to: full)
    let keep = whiteText
        .applyingFilter("CIMultiplyCompositing", parameters: [kCIInputBackgroundImageKey: labels])
        .applyingFilter("CIMaximumCompositing", parameters: [kCIInputBackgroundImageKey: windows])
    let result = sharp.applyingFilter("CIBlendWithMask", parameters: [
        kCIInputBackgroundImageKey: blurred, kCIInputMaskImageKey: keep,
    ])
    return coreImage.createCGImage(result, from: full, format: .RGBA8, colorSpace: sRGB)!
}

var frameCache: [String: CGImage] = [:]
func frame(_ segment: Segment, at source: Double) -> CGImage {
    let key = "\(Int((source * 120).rounded()))-\(segment.hidesID)"
    if let cached = frameCache[key] { return cached }
    if frameCache.count > 8 { frameCache.removeAll() }
    let raw = try! generator.copyCGImage(at: CMTime(seconds: source, preferredTimescale: 600), actualTime: nil)
    let image = segment.hidesID ? hidingID(raw) : raw
    frameCache[key] = image
    return image
}

// MARK: - Drawing

func drawBackground(_ ctx: CGContext) {
    ctx.setFillColor(color(background).cgColor)
    ctx.fill(canvas)
    let glow = CGGradient(colorsSpace: sRGB, colors: [color(0xFFE3D6).cgColor, color(0xFFE3D6, 0).cgColor] as CFArray,
                          locations: [0, 1])!
    let centre = CGPoint(x: screen.midX, y: screen.midY)
    ctx.drawRadialGradient(glow, startCenter: centre, startRadius: 0, endCenter: centre, endRadius: 700, options: [])
}

func drawPhone(_ image: CGImage, over previous: CGImage?, mix: CGFloat, _ ctx: CGContext) {
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -24), blur: 60, color: color(0x121416, 0.28).cgColor)
    ctx.addPath(rounded(screen.insetBy(dx: -bezel, dy: -bezel), screenRadius + bezel))
    ctx.setFillColor(color(0x0E0F11).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(rounded(screen, screenRadius))
    ctx.clip()
    if let previous { draw(previous, in: screen, ctx) }
    ctx.setAlpha(previous == nil ? 1 : mix)
    draw(image, in: screen, ctx)
    ctx.restoreGState()
}

/// The stopwatch: digits in fixed-width cells so the number does not jitter while it runs.
func drawStopwatch(_ seconds: Double, stopped: Bool, x: CGFloat, y: CGFloat) {
    let hex = stopped ? success : accentText
    let digitWidth = (0...9).map { styled("\($0)", "Poppins-ExtraBold", 112, hex).size().width }.max()!
    var cursor = x
    for character in String(format: "%.1f", seconds) {
        let glyph = styled(String(character), "Poppins-ExtraBold", 112, hex)
        let cell = character.isNumber ? digitWidth : glyph.size().width
        draw(glyph, x: cursor + (cell - glyph.size().width) / 2, y: y, width: 400)
        cursor += cell
    }
    draw(styled("s", "Poppins-Bold", 60, hex), x: cursor + 14, y: y + 62, width: 200)
    draw(styled("from Charge to Paid", "Poppins-Medium", 28, inkSecondary), x: x + 4, y: y + 150, width: 600)
}

/// The scenes: caption on the left, the phone on the right. `time` runs from 0 to `scenesLength`.
func drawScenes(_ time: Double, _ ctx: CGContext) {
    let index = segments.indices.last { starts[$0] <= time } ?? 0
    let segment = segments[index], local = time - starts[index]
    let source = min(segment.from + local * segment.speed, segment.to - 1.0 / 60)

    drawBackground(ctx)
    draw(wordmark(40), x: textLeft, y: 72, width: 600)

    func line(_ text: (CGFloat) -> NSAttributedString, since: Double, y: CGFloat) -> CGFloat {
        let alpha = ramp(time, from: since, over: captionFade)
        return draw(text(alpha), x: textLeft, y: y + (1 - alpha) * 14, width: textWidth)
    }
    var y: CGFloat = 330
    y += line({ styled(segment.caption.eyebrow, "Poppins-SemiBold", 26, accentText, alpha: $0, kern: 4) },
              since: eyebrowSince[index], y: y) + 22
    y += line({ styled(segment.caption.headline, "Poppins-Bold", 76, ink, alpha: $0, lineHeight: 90, kern: -1) },
              since: headlineSince[index], y: y) + 20
    _ = line({ styled(segment.caption.sub, "Poppins-Regular", 34, inkSecondary, alpha: $0, lineHeight: 48) },
             since: subSince[index], y: y)

    if let stopwatch = segment.stopwatch {
        let stopped = source >= stopwatch.paid
        drawStopwatch(max(0, min(source, stopwatch.paid) - stopwatch.tap), stopped: stopped, x: textLeft, y: 730)
    }

    if let zoom = segment.zoom, source >= zoom.from {
        let image = frame(segment, at: source), scale = CGFloat(image.width) / sourceWidth
        let part = image.cropping(to: zoom.rect.applying(CGAffineTransform(scaleX: scale, y: scale)))!
        let panelWidth = min(820, 380 * zoom.rect.width / zoom.rect.height)  // never taller than 380: it sits near the bottom edge
        let panel = CGRect(x: textLeft, y: 660, width: panelWidth, height: panelWidth * zoom.rect.height / zoom.rect.width)
        ctx.saveGState()
        ctx.setAlpha(ramp(time, from: starts[index] + (zoom.from - segment.from) / segment.speed, over: 0.4))
        ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 40, color: color(ink, 0.16).cgColor)
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        ctx.addPath(rounded(panel, 28))
        ctx.clip()
        draw(part, in: panel, ctx)
        ctx.endTransparencyLayer()
        ctx.restoreGState()
    }

    // A short dissolve softens every jump in the recording; continuous pieces need none.
    let jumped = index > 0 && segments[index - 1].to != segment.from && local < dissolve
    let previous = jumped ? frame(segments[index - 1], at: segments[index - 1].to - 1.0 / 60) : nil
    drawPhone(frame(segment, at: source), over: previous, mix: ramp(local, from: 0, over: dissolve), ctx)
}

/// The title and the end card: the wordmark and up to two lines, coming in one after another.
func drawCard(_ time: Double, lines: [String], _ ctx: CGContext) {
    drawBackground(ctx)
    draw(wordmark(190, alpha: ramp(time, from: 0.1, over: 0.5), centered: true), x: 0, y: 300, width: CGFloat(width))
    if let first = lines.first {
        draw(styled(first, "Poppins-SemiBold", 60, ink, alpha: ramp(time, from: 0.8, over: 0.5), centered: true),
             x: 0, y: 590, width: CGFloat(width))
    }
    if lines.count > 1 {
        draw(styled(lines[1], "Poppins-Regular", 38, inkSecondary, alpha: ramp(time, from: 1.7, over: 0.5), centered: true),
             x: 0, y: 700, width: CGFloat(width))
    }
}

func render(_ time: Double, _ ctx: CGContext) {
    ctx.saveGState()
    ctx.translateBy(x: 0, y: CGFloat(height))
    ctx.scaleBy(x: 1, y: -1)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
    defer { NSGraphicsContext.current = nil; ctx.restoreGState() }

    func card(alpha: CGFloat, _ body: () -> Void) {
        ctx.saveGState()
        ctx.setAlpha(alpha)
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        body()
        ctx.endTransparencyLayer()
        ctx.restoreGState()
    }
    let endStart = titleLength + scenesLength
    if time < titleLength {
        if time > titleLength - cardFade { drawScenes(0, ctx) }
        card(alpha: 1 - ramp(time, from: titleLength - cardFade, over: cardFade)) {
            drawCard(time, lines: ["Pay with your face.", "No card. No phone. No PIN."], ctx)
        }
    } else if time < endStart {
        drawScenes(time - titleLength, ctx)
    } else {
        if time < endStart + cardFade { drawScenes(scenesLength - 0.001, ctx) }
        card(alpha: ramp(time, from: endStart, over: cardFade)) {
            drawCard(time - endStart, lines: ["Pay with your face."], ctx)
        }
    }
}

// MARK: - Output

print(String(format: "scenes %.2f s, total %.2f s", scenesLength, total))
for (i, segment) in segments.enumerated() {
    print(String(format: "%5.2f  source %5.2f–%5.2f  %@", titleLength + starts[i], segment.from, segment.to, segment.caption.headline))
}

if arguments.count > 4 {  // check frames
    for time in arguments[4].split(separator: ",").compactMap({ Double($0) }) {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        render(time, ctx)
        let jpeg = NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .jpeg, properties: [.compressionFactor: 0.85])!
        try jpeg.write(to: URL(fileURLWithPath: arguments[3]).appendingPathComponent(String(format: "frame-%05.2f.jpg", time)))
    }
    exit(0)
}

let output = URL(fileURLWithPath: arguments[3])
try? FileManager.default.removeItem(at: output)
let writer = try AVAssetWriter(outputURL: output, fileType: .mp4)
let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
    AVVideoCodecKey: AVVideoCodecType.h264,
    AVVideoWidthKey: width,
    AVVideoHeightKey: height,
    AVVideoCompressionPropertiesKey: [
        AVVideoAverageBitRateKey: 14_000_000,
        AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
        AVVideoExpectedSourceFrameRateKey: fps,
        AVVideoMaxKeyFrameIntervalKey: fps,
    ],
    AVVideoColorPropertiesKey: [
        AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
        AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
        AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
    ],
])
let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
    kCVPixelBufferWidthKey as String: width,
    kCVPixelBufferHeightKey as String: height,
])
writer.add(input)
guard writer.startWriting() else { fatalError("cannot write \(output.path): \(String(describing: writer.error))") }
writer.startSession(atSourceTime: .zero)

let frameCount = Int((total * Double(fps)).rounded())
for number in 0..<frameCount {
    while !input.isReadyForMoreMediaData { usleep(2_000) }
    var buffer: CVPixelBuffer?
    CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &buffer)
    guard let buffer else { fatalError("no pixel buffer") }
    CVPixelBufferLockBaseAddress(buffer, [])
    autoreleasepool {
        let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height, bitsPerComponent: 8,
                            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: sRGB,
                            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        render(Double(number) / Double(fps), ctx)
    }
    CVPixelBufferUnlockBaseAddress(buffer, [])
    guard adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(number), timescale: CMTimeScale(fps))) else {
        fatalError("frame \(number) was refused: \(String(describing: writer.error))")
    }
    if number % (fps * 5) == 0 { print("rendered \(number / fps) s of \(Int(total)) s") }
}
input.markAsFinished()
let finished = DispatchSemaphore(value: 0)
writer.finishWriting { finished.signal() }
finished.wait()
guard writer.status == .completed else { fatalError("writing failed: \(String(describing: writer.error))") }
print("wrote \(output.path)")
