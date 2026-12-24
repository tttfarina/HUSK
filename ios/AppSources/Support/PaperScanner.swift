import SwiftUI
import Vision
import VisionKit

/// The camera of the system for a sheet of paper, then the reading of its lines. Everything happens on the phone.
struct PaperScanner: UIViewControllerRepresentable {
    /// The lines read, top to bottom. Empty = closed without anything.
    let onLines: ([String]) -> Void

    static var isAvailable: Bool { VNDocumentCameraViewController.isSupported }
    nonisolated private static let maxPages = 4

    func makeCoordinator() -> Coordinator { Coordinator(onLines: onLines) }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let camera = VNDocumentCameraViewController()
        camera.delegate = context.coordinator
        return camera
    }

    func updateUIViewController(_ camera: VNDocumentCameraViewController, context: Context) {}

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        private let onLines: ([String]) -> Void

        init(onLines: @escaping ([String]) -> Void) { self.onLines = onLines }

        func documentCameraViewController(
            _ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan
        ) {
            let pages = (0..<min(scan.pageCount, PaperScanner.maxPages)).compactMap { scan.imageOfPage(at: $0).cgImage }
            let finish = onLines
            DispatchQueue.global(qos: .userInitiated).async {
                let lines = pages.flatMap(PaperScanner.read)
                DispatchQueue.main.async { finish(lines) }
            }
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { onLines([]) }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            onLines([])
        }
    }

    nonisolated private static func read(_ image: CGImage) -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = L10n.isFrench ? ["fr-FR", "en-US"] : ["en-US", "fr-FR"]
        try? VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).sorted { $0.boundingBox.midY > $1.boundingBox.midY }
            .compactMap { $0.topCandidates(1).first?.string.trimmingCharacters(in: CharacterSet(charactersIn: "-•*–·☐□ ")) }
            .filter { $0.contains(where: \.isLetter) }
            .map { String($0.prefix(200)) }
    }
}
