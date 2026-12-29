import SwiftUI
import Vision
import VisionKit

/// Shows the camera and reports the QR codes it sees.
struct CodeScanner: UIViewControllerRepresentable {
  /// Called with what each code says as it comes into view.
  let onCode: (String) -> Void

  /// Called when the camera cannot be used after all.
  let onUnavailable: () -> Void

  static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator _: Reader)
  {
    scanner.stopScanning()
  }

  func makeCoordinator() -> Reader {
    Reader(onCode: onCode, onUnavailable: onUnavailable)
  }

  func makeUIViewController(context: Context) -> DataScannerViewController {
    let scanner = DataScannerViewController(
      recognizedDataTypes: [.barcode(symbologies: [.qr])],
      isGuidanceEnabled: false,
      isHighlightingEnabled: true
    )
    scanner.delegate = context.coordinator
    return scanner
  }

  func updateUIViewController(_ scanner: DataScannerViewController, context _: Context) {
    guard !scanner.isScanning else { return }
    do {
      try scanner.startScanning()
    } catch {
      Task { onUnavailable() }
    }
  }

  final class Reader: DataScannerViewControllerDelegate {
    private let onCode: (String) -> Void
    private let onUnavailable: () -> Void

    init(onCode: @escaping (String) -> Void, onUnavailable: @escaping () -> Void) {
      self.onCode = onCode
      self.onUnavailable = onUnavailable
    }

    func dataScanner(
      _: DataScannerViewController,
      didAdd addedItems: [RecognizedItem],
      allItems _: [RecognizedItem]
    ) {
      addedItems.lazy.compactMap(\.code).first.map(onCode)
    }

    func dataScanner(
      _: DataScannerViewController,
      becameUnavailableWithError _: DataScannerViewController.ScanningUnavailable
    ) {
      onUnavailable()
    }
  }
}

extension RecognizedItem {
  /// What a code says, if the item is one.
  fileprivate var code: String? {
    if case .barcode(let barcode) = self { barcode.payloadStringValue } else { nil }
  }
}
