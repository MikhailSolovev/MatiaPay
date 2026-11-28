import AVFoundation
import CaptureCore
import CoreImage
import CoreVideo
import Foundation

public enum FrameEncoder {
  // One context for the whole app: creating one is slow, and it is safe to use from any thread.
  private static let context = CIContext()

  /// The frame as a JPEG, scaled down so its longest side is at most `maxLongSide`. The pixels are already
  /// upright, so no EXIF orientation is written: what the face service decodes is what the depth map lies over.
  public static func jpeg(_ frame: CameraFrame, maxLongSide: Double = UploadBudget.maxLongSide, quality: Double = 0.8) -> Data? {
    frame.image.withUnsafeBuffer { buffer in
      var image = CIImage(cvPixelBuffer: buffer)
      let target = UploadBudget.encodedSize(of: image.extent.size, maxLongSide: maxLongSide)
      if target != image.extent.size {
        image = image.applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: target.width / image.extent.width])
      }
      let options = [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): quality]
      return context.jpegRepresentation(of: image, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, options: options)
    }
  }
}

public enum DepthConversion {
  /// A TrueDepth capture as the contract's depth map: float16 metres, row by row, holes kept as NaN.
  /// Disparity (1/metres), which the camera may deliver instead of depth, is converted by AVFoundation.
  public static func depthMap(from depthData: AVDepthData) -> DepthMap? {
    let depth = depthData.depthDataType == kCVPixelFormatType_DepthFloat16
      ? depthData : depthData.converting(toDepthDataType: kCVPixelFormatType_DepthFloat16)
    let buffer = depth.depthDataMap
    CVPixelBufferLockBaseAddress(buffer, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }

    let (width, height, rowBytes) = (CVPixelBufferGetWidth(buffer), CVPixelBufferGetHeight(buffer), CVPixelBufferGetBytesPerRow(buffer))
    // Rows may be padded past width * 2 bytes: copy each row without its padding.
    // Float16 in memory is little-endian on every Apple device, as the contract wants it.
    var data = Data(capacity: width * height * 2)
    for row in 0..<height {
      data.append(Data(bytesNoCopy: base + row * rowBytes, count: width * 2, deallocator: .none))
    }
    return DepthMap(width: width, height: height, data: data)
  }
}
