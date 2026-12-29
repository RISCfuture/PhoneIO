import CoreImage
import CoreImage.CIFilterBuiltins

/// A QR code drawn with block characters.
struct QRCode {
  private static let quietZone = 2

  private let modules: [[Bool]]

  /// The code as lines of text, two modules to a character row, dark on light.
  var terminalArt: String {
    let width = (modules.first?.count ?? 0) + 2 * Self.quietZone
    let blank = [Bool](repeating: false, count: width)
    let padding = [Bool](repeating: false, count: Self.quietZone)
    let rows =
      Array(repeating: blank, count: Self.quietZone)
      + modules.map { padding + $0 + padding }
      + Array(repeating: blank, count: Self.quietZone)
    return stride(from: 0, to: rows.count, by: 2)
      .map { index in
        let upper = rows[index]
        let lower = index + 1 < rows.count ? rows[index + 1] : blank
        return zip(upper, lower).map(Self.glyph).joined()
      }
      .joined(separator: "\n")
  }

  init(_ message: String) {
    let filter = CIFilter.qrCodeGenerator()
    filter.message = Data(message.utf8)
    filter.correctionLevel = "L"
    modules = filter.outputImage.map(Self.modules) ?? []
  }

  /// One character for two stacked modules, drawn light-on-dark so dark modules read as ink.
  private static func glyph(upper: Bool, lower: Bool) -> String {
    switch (upper, lower) {
      case (true, true): " "
      case (true, false): "▄"
      case (false, true): "▀"
      case (false, false): "█"
    }
  }

  private static func modules(of image: CIImage) -> [[Bool]] {
    let width = Int(image.extent.width), height = Int(image.extent.height)
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    unsafe CIContext().render(
      image,
      toBitmap: &pixels,
      rowBytes: width * 4,
      bounds: image.extent,
      format: .RGBA8,
      colorSpace: CGColorSpaceCreateDeviceRGB()
    )
    return (0..<height).map { row in
      (0..<width).map { column in pixels[(row * width + column) * 4] < 128 }
    }
  }
}
