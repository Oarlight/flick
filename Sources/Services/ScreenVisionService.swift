import AppKit
import ImageIO
import OSLog
import Vision

/// On-demand screen region capture (system `screencapture -i`) + Apple Vision text / QR recognition.
/// Holds no memory while idle.
public enum ScreenVisionService {
    private static let logger = Logger(subsystem: "com.nidhogg.quickpad", category: "ScreenVision")

    public enum Outcome: Sendable {
        case found(String)
        case cancelled
        case empty
        case failed(String)
    }

    public enum Mode: Sendable { case text, qrCode }

    public static func captureAndRecognize(_ mode: Mode) async -> Outcome {
        guard let image = await captureRegion() else { return .cancelled }
        return await Task.detached(priority: .userInitiated) {
            switch mode {
            case .text: return recognizeText(in: image)
            case .qrCode: return detectCodes(in: image)
            }
        }.value
    }

    private static func captureRegion() async -> CGImage? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("quickpad-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: url) }
        let output = await ScriptRunner.run("/usr/sbin/screencapture", arguments: ["-i", "-x", url.path], stdin: nil, environment: [:])
        guard output.succeeded,
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }
        return image
    }

    private static func recognizeText(in image: CGImage) -> Outcome {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]
        do {
            try VNImageRequestHandler(cgImage: image).perform([request])
            let text = (request.results ?? [])
                .compactMap { $0.topCandidates(1).first?.string }
                .joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? .empty : .found(text)
        } catch {
            logger.error("Vision OCR failed: \(error.localizedDescription, privacy: .public)")
            return .failed(error.localizedDescription)
        }
    }

    private static func detectCodes(in image: CGImage) -> Outcome {
        let request = VNDetectBarcodesRequest()
        do {
            try VNImageRequestHandler(cgImage: image).perform([request])
            let payloads = (request.results ?? []).compactMap(\.payloadStringValue)
            return payloads.isEmpty ? .empty : .found(payloads.joined(separator: "\n"))
        } catch {
            logger.error("Vision barcode failed: \(error.localizedDescription, privacy: .public)")
            return .failed(error.localizedDescription)
        }
    }
}
