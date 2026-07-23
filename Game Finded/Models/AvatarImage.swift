//
//  AvatarImage.swift
//  Game Finded
//
//  Pure, side-effect-free preparation of a picked photo before it goes to Storage.
//  PhotosPicker hands back the untouched camera original — a full-resolution 4000×3000
//  file several megabytes large, frequently HEIC rather than JPEG, and usually carrying
//  an EXIF orientation flag. An avatar is only ever drawn in a small circle, so this
//  downsamples it, bakes the orientation into the pixels, and re-encodes it as real
//  JPEG. That last part matters beyond size: the upload declares `image/jpeg`, so HEIC
//  bytes under that content type render on iOS but break the web app.
//
//  Like MatchRanker / MatchUrgency this is stateless and fully unit-tested.
//

import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

nonisolated enum AvatarImage {

    // MARK: - Tuning

    /// Longest edge, in pixels. Avatars render at ~44–120pt, so 512 covers @3x with
    /// room for the larger profile header while keeping the upload well under a
    /// megabyte.
    static let maxDimension = 512

    /// High enough that the circle-cropped result stays clean, low enough to matter.
    static let jpegQuality = 0.85

    // MARK: - Preparation

    /// Downsamples `data` so its longest edge is at most `maxDimension`, applies any
    /// EXIF orientation, and re-encodes it as baseline JPEG.
    ///
    /// Returns `nil` when the bytes aren't a decodable image. Never upscales — a photo
    /// already inside the cap keeps its dimensions and is only re-encoded.
    static func prepare(
        _ data: Data,
        maxDimension: Int = AvatarImage.maxDimension,
        quality: Double = AvatarImage.jpegQuality
    ) -> Data? {
        guard maxDimension > 0,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0 else { return nil }

        // Thumbnail generation decodes straight to the target size, so the 12MP
        // original is never fully realized in memory. `WithTransform` rotates the
        // pixels per the EXIF flag, so the re-encoded file needs no orientation tag.
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxDimension
        ]
        guard let scaled = CGImageSourceCreateThumbnailAtIndex(
            source, 0, options as CFDictionary
        ) else { return nil }

        return encodeJPEG(scaled, quality: quality)
    }

    // MARK: - Encoding

    private static func encodeJPEG(_ image: CGImage, quality: Double) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output, UTType.jpeg.identifier as CFString, 1, nil
        ) else { return nil }

        CGImageDestinationAddImage(destination, image, [
            kCGImageDestinationLossyCompressionQuality: quality
        ] as CFDictionary)

        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}

// MARK: - Errors

/// Raised when a picked photo can't be decoded at all, so the upload fails loudly
/// instead of shipping unreadable bytes to Storage under a JPEG content type.
nonisolated enum AvatarImageError: LocalizedError {
    case unreadable

    var errorDescription: String? {
        "That photo couldn't be read. Please pick a different one."
    }
}
