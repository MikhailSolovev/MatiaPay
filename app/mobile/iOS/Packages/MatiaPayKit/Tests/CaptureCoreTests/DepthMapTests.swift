import CaptureCore
import CaptureFixtures
import CoreGraphics
import Foundation
import Testing

@Suite struct DepthMapTests {
  @Test func float16LittleEndianRowMajor() throws {
    // 3 wide, 2 high: 0.5 m, 1 m, a hole; second row 0.25 m, 0.3 m, 0 (also a hole).
    let map = try #require(DepthMap(width: 3, height: 2, metres: [0.5, 1, .nan, 0.25, 0.3, 0]))
    #expect(map.data.count == 12)
    // IEEE 754 half precision: 0.5 = 0x3800, 1.0 = 0x3C00, 0.25 = 0x3400; low byte first.
    #expect([UInt8](map.data.prefix(4)) == [0x00, 0x38, 0x00, 0x3C])
    #expect([UInt8](map.data[6..<8]) == [0x00, 0x34])
    let back = map.metres
    #expect(back[0] == 0.5 && back[1] == 1 && back[2].isNaN && back[3] == 0.25 && back[5] == 0)
    #expect(abs(back[4] - 0.3) < 0.0002) // float16 keeps about 0.1 mm at arm's length
    #expect(abs(map.validShare - 4.0 / 6.0) < 1e-9)
  }

  @Test func sizeMustMatchTheData() {
    #expect(DepthMap(width: 3, height: 2, data: Data(count: 12)) != nil)
    #expect(DepthMap(width: 3, height: 2, data: Data(count: 10)) == nil)
    #expect(DepthMap(width: 0, height: 2, data: Data()) == nil)
    #expect(DepthMap(width: 3, height: 2, metres: [1, 2, 3]) == nil)
  }

  @Test func sameShapeAsThePicture() throws {
    let portrait = try #require(DepthMap(width: 480, height: 640, data: Data(count: 480 * 640 * 2)))
    #expect(portrait.hasShape(ofImage: CGSize(width: 1080, height: 1440)))
    #expect(!portrait.hasOrientation(ofImage: CGSize(width: 1440, height: 1080))) // the face service aborts on this one
    #expect(portrait.hasOrientation(ofImage: CGSize(width: 1080, height: 1920)))
    #expect(!portrait.hasShape(ofImage: CGSize(width: 1080, height: 1920))) // 9:16 picture, 3:4 map: read at the wrong place
  }

  /// Writes a map with a face-like bump and a flat one, for crosscheck/depth_score.py (the face service's own code) to score.
  @Test func writesMapsForTheFaceService() throws {
    guard let dir = ProcessInfo.processInfo.environment["DEPTH_OUT_DIR"] else { return }
    try DepthMap.syntheticFace().data.write(to: URL(fileURLWithPath: dir + "/face_480x640.f16"))
    try DepthMap.flatWall().data.write(to: URL(fileURLWithPath: dir + "/flat_480x640.f16"))
  }
}

@Suite struct UploadBudgetTests {
  @Test func encodedSize() {
    #expect(UploadBudget.encodedSize(of: CGSize(width: 1080, height: 1440)) == CGSize(width: 1080, height: 1440))
    #expect(UploadBudget.encodedSize(of: CGSize(width: 3024, height: 4032)) == CGSize(width: 1080, height: 1440))
    #expect(UploadBudget.encodedSize(of: CGSize(width: 1080, height: 1920)) == CGSize(width: 810, height: 1440))
    #expect(UploadBudget.encodedSize(of: CGSize(width: 480, height: 640)) == CGSize(width: 480, height: 640)) // never scaled up
    #expect(UploadBudget.encodedSize(of: CGSize(width: 1080, height: 1920), maxLongSide: 1920) == CGSize(width: 1080, height: 1920))
  }

  @Test func paymentEvidenceFitsWithRoom() throws {
    let depth = try #require(DepthMap(width: 480, height: 640, data: Data(count: 480 * 640 * 2)))
    #expect(depth.data.count == 614_400)
    // Three JPEGs of 600 kB each, far more than a 1080 x 1440 camera frame takes, and the depth map.
    let bytes = UploadBudget.requestBytes(jpegs: [600_000, 600_000, 600_000], depthMaps: [depth])
    #expect(bytes == 2_414_720)
    #expect(UploadBudget.fits(jpegs: [600_000, 600_000, 600_000], depthMaps: [depth]))
    #expect(bytes * 3 < UploadBudget.serverLimitBytes)
    #expect(!UploadBudget.fits(jpegs: [2_000_000, 2_000_000], depthMaps: [depth]))
  }
}

@Suite struct CameraFormatPickerTests {
  // What a TrueDepth camera typically offers (the real list must be read on the phone).
  let formats = [
    CameraFormatInfo(width: 640, height: 480, hasDepth: true),
    CameraFormatInfo(width: 1280, height: 720, hasDepth: true),
    CameraFormatInfo(width: 1440, height: 1080, hasDepth: true),
    CameraFormatInfo(width: 1920, height: 1080, hasDepth: true),
    CameraFormatInfo(width: 1920, height: 1440, hasDepth: true),
    CameraFormatInfo(width: 3088, height: 2316, hasDepth: true),
    CameraFormatInfo(width: 4032, height: 3024, hasDepth: false),
  ]

  @Test func smallestFourByThreeOfAtLeast1440WithDepth() {
    #expect(CameraFormatPicker.faceFormat(formats, needsDepth: true) == 2)
    #expect(CameraFormatPicker.faceFormat(Array(formats.prefix(2)), needsDepth: true) == 0) // nothing big enough: the largest 4:3
    #expect(CameraFormatPicker.faceFormat([formats[1], formats[3]], needsDepth: true) == nil) // no 4:3 at all
    #expect(CameraFormatPicker.faceFormat([formats[6]], needsDepth: true) == nil)
    #expect(CameraFormatPicker.faceFormat([formats[6]], needsDepth: false) == 0)
  }
}

@Suite struct AspectFillTests {
  @Test func guideRectangleInThePicture() {
    // A 1080 x 1920 picture filling a 393 x 852 screen: scaled by 852/1920, 43 points cut off left and right.
    let region = AspectFill.imageRegion(
      for: CGRect(x: 36, y: 260, width: 321, height: 202), viewSize: CGSize(width: 393, height: 852), imageSize: CGSize(width: 1080, height: 1920)
    )
    let shownWidth = 1080.0 * 852 / 1920
    #expect(abs(region.minX - (36 + (shownWidth - 393) / 2) / shownWidth) < 1e-9)
    #expect(abs(region.width - 321 / shownWidth) < 1e-9)
    #expect(abs(region.minY - 260.0 / 852) < 1e-9)
    #expect(abs(region.height - 202.0 / 852) < 1e-9)
    // A rectangle bigger than the screen is cut to the picture.
    #expect(AspectFill.imageRegion(for: CGRect(x: -500, y: -500, width: 5000, height: 5000), viewSize: CGSize(width: 393, height: 852), imageSize: CGSize(width: 1080, height: 1920)) == CGRect(x: 0, y: 0, width: 1, height: 1))
  }
}
