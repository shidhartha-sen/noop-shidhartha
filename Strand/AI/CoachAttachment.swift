import Foundation
import ImageIO
import UniformTypeIdentifiers

/// One file the wearer attached to their next Coach question from the composer's + menu (Camera, Photos
/// or Files). It rides that one question only: it is sent with it, shown as a label on the question's
/// bubble, and never stored, so later turns and a reopened chat carry the question's text alone.
///
/// Images are downscaled and re-encoded as JPEG before they are kept, so a 12 MP photo is a few hundred
/// kilobytes on the wire rather than several megabytes.
struct CoachAttachment: Equatable {
    enum Kind: Equatable { case image, pdf, text }

    let kind: Kind
    /// Shown on the chip and the bubble ("Photo", or the file's name).
    let name: String
    /// Base64 JPEG for an image, base64 PDF for a PDF, the file's text for a text file.
    let payload: String

    /// The longest side an attached image is scaled down to.
    static let maxImagePixels = 1600
    /// Text files are cut to this many characters, so one large export cannot crowd out the question.
    static let maxTextCharacters = 60_000
    /// PDFs over this many bytes are refused rather than sent.
    static let maxPDFBytes = 20 * 1024 * 1024

    /// An image from raw file data (any format ImageIO reads, HEIC included), scaled and re-encoded as
    /// JPEG with its orientation applied. Nil if the data is not an image.
    static func image(from data: Data, name: String) -> CoachAttachment? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxImagePixels,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return CoachAttachment(kind: .image, name: name, payload: (out as Data).base64EncodedString())
    }

    /// A file picked in Files: an image, a PDF, or anything that reads as UTF-8 text. Nil when it is
    /// none of those, or a PDF over the size cap.
    static func file(from data: Data, url: URL) -> CoachAttachment? {
        let name = url.lastPathComponent
        let type = UTType(filenameExtension: url.pathExtension)
        if type?.conforms(to: .image) == true { return image(from: data, name: name) }
        if type?.conforms(to: .pdf) == true {
            guard data.count <= maxPDFBytes else { return nil }
            return CoachAttachment(kind: .pdf, name: name, payload: data.base64EncodedString())
        }
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        return CoachAttachment(kind: .text, name: name, payload: String(text.prefix(maxTextCharacters)))
    }

    /// The file's text as it is added to the question for a provider that takes text only.
    var inlineText: String {
        "Attached file \"\(name)\":\n\(payload)"
    }
}
