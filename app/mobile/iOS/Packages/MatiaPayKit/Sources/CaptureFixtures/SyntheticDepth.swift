import CaptureCore
import Foundation

extension DepthMap {
  /// A depth map as a TrueDepth camera would see a face in the middle of the picture, 45 cm away: a surface
  /// curving back like a head with a nose-sized 2.5 cm bump (the shape of the face service's own test).
  /// The backend's depth check passes it; `flatWall` it refuses.
  public static func syntheticFace(width: Int = 480, height: Int = 640) -> DepthMap {
    make(width, height) { x, y in
      let r2 = Float((x - width / 2) * (x - width / 2) + (y - height / 2) * (y - height / 2))
      return 0.45 + 0.00002 * r2 / 10 - 0.025 * exp(-r2 / (2 * 15 * 15))
    }
  }

  /// A tilted flat surface: a printed photo or a screen held up to the camera.
  public static func flatWall(width: Int = 480, height: Int = 640) -> DepthMap {
    make(width, height) { x, y in 0.45 + 0.0005 * Float(x) + 0.0002 * Float(y) }
  }

  private static func make(_ width: Int, _ height: Int, _ metres: (Int, Int) -> Float) -> DepthMap {
    var values: [Float] = []
    for y in 0..<height {
      for x in 0..<width { values.append(metres(x, y)) }
    }
    return DepthMap(width: width, height: height, metres: values)!
  }
}
