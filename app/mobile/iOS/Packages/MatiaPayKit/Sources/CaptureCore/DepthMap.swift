import CoreGraphics
import Foundation

/// `matiapay.common.v1.DepthMap`: width * height float16 values, little-endian, row-major, depth in metres,
/// covering the same field of view as the picture it travels with. Holes are NaN (or 0).
public struct DepthMap: Sendable, Equatable {
  public let width: Int
  public let height: Int
  public let data: Data

  /// nil unless `data` holds exactly width * height float16 values (the contract's rule `depth_map.data_size`).
  public init?(width: Int, height: Int, data: Data) {
    guard width > 0, height > 0, data.count == width * height * 2 else { return nil }
    self.width = width
    self.height = height
    self.data = data
  }

  /// From metres, row by row from the top-left corner.
  public init?(width: Int, height: Int, metres: [Float]) {
    var data = Data(capacity: metres.count * 2)
    for value in metres {
      withUnsafeBytes(of: Float16(value).bitPattern.littleEndian) { data.append(contentsOf: $0) }
    }
    self.init(width: width, height: height, data: data)
  }

  /// The values back in metres, as the face service reads them (`np.frombuffer(data, "<f2")`).
  public var metres: [Float] {
    data.withUnsafeBytes { raw in
      (0..<width * height).map { Float(Float16(bitPattern: UInt16(littleEndian: raw.loadUnaligned(fromByteOffset: $0 * 2, as: UInt16.self)))) }
    }
  }

  /// The face service refuses a map that is landscape when the picture is portrait, or the other way round
  /// (server.py: "orientation differs from the image"). Same test, to fail on the phone instead.
  public func hasOrientation(ofImage size: CGSize) -> Bool {
    (width > height) == (size.width > size.height)
  }

  /// "Covering the same field of view" can only hold when both have the same shape. The face service maps a
  /// face box onto the map by plain scaling, so a map of another shape would be read at the wrong place, silently.
  public func hasShape(ofImage size: CGSize, tolerance: Double = 0.02) -> Bool {
    hasOrientation(ofImage: size) && abs(Double(width) / Double(height) - Double(size.width / size.height)) <= tolerance
  }

  /// Share of the values that are a real distance (finite and above zero), 0..1.
  public var validShare: Double {
    Double(metres.count { $0.isFinite && $0 > 0 }) / Double(width * height)
  }
}

/// Size sums for the calls that carry pictures. The Go backend takes requests up to 8 MiB
/// (internal/app/grpc/server.go: maxRecvMsgSizeBytes = 8 << 20).
public enum UploadBudget {
  public static let serverLimitBytes = 8 << 20
  /// What the app allows itself: half the limit.
  public static let appLimitBytes = 4 << 20

  /// Longest side of a JPEG the app sends. 1440 keeps a 4:3 camera frame at 1080 x 1440.
  public static let maxLongSide = 1440.0

  /// The size to encode a picture at: scaled down so its longest side is at most `maxLongSide`, never up.
  public static func encodedSize(of size: CGSize, maxLongSide: Double = maxLongSide) -> CGSize {
    let scale = min(1, maxLongSide / Double(max(size.width, size.height)))
    return CGSize(width: (Double(size.width) * scale).rounded(), height: (Double(size.height) * scale).rounded())
  }

  /// Bytes of the request body: the pictures, the depth maps, and a generous 64 bytes of protobuf framing each.
  public static func requestBytes(jpegs: [Int], depthMaps: [DepthMap] = []) -> Int {
    jpegs.reduce(0, +) + depthMaps.reduce(0) { $0 + $1.data.count } + 64 * (jpegs.count + depthMaps.count + 1)
  }

  public static func fits(jpegs: [Int], depthMaps: [DepthMap] = []) -> Bool {
    requestBytes(jpegs: jpegs, depthMaps: depthMaps) <= appLimitBytes
  }
}

/// A camera format as the format picker sees it.
public struct CameraFormatInfo: Sendable, Equatable {
  public var width: Int
  public var height: Int
  public var hasDepth: Bool
  public var maxFrameRate: Double

  public init(width: Int, height: Int, hasDepth: Bool, maxFrameRate: Double = 30) {
    self.width = width
    self.height = height
    self.hasDepth = hasDepth
    self.maxFrameRate = maxFrameRate
  }
}

public enum CameraFormatPicker {
  /// Index of the format for face capture: 4:3 (in portrait the widest view, room for a hand next to the face),
  /// 30 frames per second, depth when asked for, and the smallest one that is at least 1440 x 1080 (else the largest).
  public static func faceFormat(_ formats: [CameraFormatInfo], needsDepth: Bool) -> Int? {
    let fitting = formats.indices.filter { i in
      let f = formats[i]
      return (!needsDepth || f.hasDepth) && f.maxFrameRate >= 30 && f.width * 3 == f.height * 4
    }
    let bigEnough = fitting.filter { formats[$0].width >= 1440 }
    return bigEnough.min { formats[$0].width < formats[$1].width } ?? fitting.max { formats[$0].width < formats[$1].width }
  }
}

public enum AspectFill {
  /// The part of the picture, as a 0..1 rectangle with the origin top-left, that a preview filling `viewSize`
  /// (aspect fill, centred) shows inside `viewRect`. Used to tell Vision where the document guide is.
  public static func imageRegion(for viewRect: CGRect, viewSize: CGSize, imageSize: CGSize) -> CGRect {
    let scale = max(viewSize.width / imageSize.width, viewSize.height / imageSize.height)
    let shown = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
    let offset = CGPoint(x: (shown.width - viewSize.width) / 2, y: (shown.height - viewSize.height) / 2)
    let region = CGRect(
      x: (viewRect.minX + offset.x) / shown.width, y: (viewRect.minY + offset.y) / shown.height,
      width: viewRect.width / shown.width, height: viewRect.height / shown.height
    )
    return region.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
  }
}
