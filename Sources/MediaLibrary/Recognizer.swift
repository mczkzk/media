import Foundation
import Vision

/// Names what is in a picture and reads the text in it. Happens on this Mac.
enum Recognizer {
    /// How large the faces are, the largest first and no more than five. 0.1 is a tenth of the picture's width and height.
    static func faces(in image: CGImage) throws -> [Double] {
        let faces = VNDetectFaceRectanglesRequest()
        try VNImageRequestHandler(cgImage: image).perform([faces])
        let sizes = (faces.results ?? []).map { Double($0.boundingBox.width * $0.boundingBox.height).squareRoot() }
        return sizes.sorted(by: >).prefix(5).map { ($0 * 1000).rounded() / 1000 }
    }

    static func tags(of image: CGImage) throws -> [String] {
        let things = VNClassifyImageRequest(), text = VNRecognizeTextRequest()
        text.recognitionLevel = .accurate
        text.recognitionLanguages = ["ja", "en"]
        try VNImageRequestHandler(cgImage: image).perform([things, text])

        // The sureness needed differs from one thing to another, and Vision knows by how much.
        let labels = (things.results ?? []).filter { $0.hasMinimumRecall(0.3, forPrecision: 0.5) && $0.confidence >= 0.1 }.map(\.identifier)
        let lines = (text.results ?? []).compactMap { $0.topCandidates(1).first?.string.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.count >= 2 && !$0.allSatisfy { $0.isNumber || $0.isPunctuation || $0.isWhitespace } }
        var seen: Set<String> = []
        // A page of a book would otherwise outweigh everything else.
        let texts = lines.filter { seen.insert($0.lowercased()).inserted }.prefix(20)
        seen = []
        return (labels.flatMap { [$0, LabelNames.japanese($0)].compactMap { $0 } } + texts).filter { seen.insert($0).inserted }
    }
}
