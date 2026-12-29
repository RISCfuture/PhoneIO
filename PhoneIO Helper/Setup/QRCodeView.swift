import CoreImage
import CoreImage.CIFilterBuiltins
import PhoneIOCore
import SwiftUI

/// A message drawn as a QR code, dark on a light ground so a camera reads it in either appearance.
struct QRCodeView: View {
  private static let side: CGFloat = 260
  private static let cornerRadius: CGFloat = 12
  private static let correctionLevel = "L"

  let message: String

  private var image: CGImage? {
    let filter = CIFilter.qrCodeGenerator()
    filter.message = Data(message.utf8)
    filter.correctionLevel = Self.correctionLevel
    return filter.outputImage.flatMap { CIContext().createCGImage($0, from: $0.extent) }
  }

  var body: some View {
    if let image {
      Image(image, scale: 1, label: Text("Pairing code"))
        .interpolation(.none)
        .resizable()
        .scaledToFit()
        .frame(width: Self.side, height: Self.side)
        .padding()
        .background(.white, in: .rect(cornerRadius: Self.cornerRadius))
        .accessibilityIdentifier("pairingQRCode")
    }
  }
}

#Preview {
  QRCodeView(message: PreviewHelper.invitation.url.absoluteString)
}
