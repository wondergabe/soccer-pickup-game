//
//  AvatarImageTests.swift
//  Game FindedTests
//
//  Unit tests for the pure avatar preparation step: oversized photos come back inside
//  the cap with their aspect ratio intact, small ones are never upscaled, EXIF
//  orientation is baked into the pixels, the output is always real JPEG regardless of
//  the input format, and undecodable bytes are rejected rather than uploaded.
//

import Testing
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@testable import Game_Finded

struct AvatarImageTests {

    // MARK: - Helpers

    /// Encodes a test image of the given pixel size, optionally tagging it with an EXIF
    /// orientation the way a camera would. The tile pattern keeps the encoders from
    /// collapsing a flat fill into a trivial byte count.
    private func makeImageData(
        width: Int,
        height: Int,
        type: UTType = .png,
        orientation: CGImagePropertyOrientation? = nil
    ) throws -> Data {
        let context = try #require(CGContext(
            data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))

        let tile = 16
        for row in 0..<max(1, height / tile) {
            for column in 0..<max(1, width / tile) {
                // Deterministic, varied colors — no randomness, so runs are repeatable.
                context.setFillColor(CGColor(
                    red: Double((row * 7 + column * 3) % 256) / 255,
                    green: Double((row * 13 + column * 5) % 256) / 255,
                    blue: Double((row * 29 + column * 11) % 256) / 255,
                    alpha: 1
                ))
                context.fill(CGRect(x: column * tile, y: row * tile, width: tile, height: tile))
            }
        }

        let image = try #require(context.makeImage())
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(
            output, type.identifier as CFString, 1, nil
        ))

        var properties: [CFString: Any] = [:]
        if let orientation {
            properties[kCGImagePropertyOrientation] = orientation.rawValue
        }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))

        return output as Data
    }

    /// Pixel dimensions actually stored in the encoded bytes.
    private func pixelSize(of data: Data) throws -> (width: Int, height: Int) {
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let properties = try #require(
            CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        )
        let width = try #require(properties[kCGImagePropertyPixelWidth] as? Int)
        let height = try #require(properties[kCGImagePropertyPixelHeight] as? Int)
        return (width, height)
    }

    private func isJPEG(_ data: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source) else { return false }
        return (type as String) == UTType.jpeg.identifier
    }

    // MARK: - Downscaling

    @Test func downscales_landscapePhoto_toCapPreservingAspect() throws {
        let original = try makeImageData(width: 2000, height: 1000)

        let prepared = try #require(AvatarImage.prepare(original, maxDimension: 512))

        let size = try pixelSize(of: prepared)
        #expect(size.width == 512)
        #expect(size.height == 256)
    }

    @Test func downscales_portraitPhoto_cappingTheLongEdge() throws {
        let original = try makeImageData(width: 1000, height: 2000)

        let prepared = try #require(AvatarImage.prepare(original, maxDimension: 512))

        let size = try pixelSize(of: prepared)
        #expect(size.width == 256)
        #expect(size.height == 512)
    }

    @Test func doesNotUpscale_whenAlreadyInsideTheCap() throws {
        let original = try makeImageData(width: 120, height: 96)

        let prepared = try #require(AvatarImage.prepare(original, maxDimension: 512))

        let size = try pixelSize(of: prepared)
        #expect(size.width == 120)
        #expect(size.height == 96)
    }

    @Test func shrinksByteSize_forAnOversizedPhoto() throws {
        // JPEG on both sides so the comparison isolates dimensions, not the codec.
        let original = try makeImageData(width: 2000, height: 1000, type: .jpeg)

        let prepared = try #require(AvatarImage.prepare(original, maxDimension: 512))

        #expect(prepared.count < original.count)
    }

    // MARK: - Orientation

    @Test func bakesInExifOrientation_swappingTheStoredDimensions() throws {
        // Orientation 6 (.right) means "rotate 90° to display", so a stored 200×100
        // photo is really a 100×200 one — exactly what an iPhone hands over.
        let original = try makeImageData(width: 200, height: 100, type: .jpeg, orientation: .right)

        let prepared = try #require(AvatarImage.prepare(original, maxDimension: 512))

        let size = try pixelSize(of: prepared)
        #expect(size.width == 100)
        #expect(size.height == 200)
    }

    // MARK: - Encoding

    @Test func alwaysEncodesJPEG_evenFromNonJPEGInput() throws {
        let png = try makeImageData(width: 300, height: 300, type: .png)
        #expect(!isJPEG(png))

        let prepared = try #require(AvatarImage.prepare(png))

        #expect(isJPEG(prepared))
    }

    // MARK: - Rejection

    @Test func returnsNil_forDataThatIsNotAnImage() {
        let junk = Data("definitely not a photo".utf8)

        #expect(AvatarImage.prepare(junk) == nil)
    }

    @Test func returnsNil_forEmptyData() {
        #expect(AvatarImage.prepare(Data()) == nil)
    }

    @Test func returnsNil_forNonPositiveMaxDimension() throws {
        let original = try makeImageData(width: 100, height: 100)

        #expect(AvatarImage.prepare(original, maxDimension: 0) == nil)
    }
}
