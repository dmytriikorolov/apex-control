import CoreGraphics
import CoreText
import Foundation
import ImageIO

public struct OLED: Equatable, Sendable {
    public static let width = 128
    public static let height = 40
    public private(set) var bytes: [UInt8]

    public init() { bytes = Array(repeating: 0, count: 640) }

    public init?(bytes: [UInt8]) {
        guard bytes.count == 640 else { return nil }
        self.bytes = bytes
    }

    public subscript(x: Int, y: Int) -> Bool {
        get { bytes[y / 8 * Self.width + x] & (1 << (y % 8)) != 0 }
        set {
            let index = y / 8 * Self.width + x
            let mask: UInt8 = 1 << (y % 8)
            if newValue { bytes[index] |= mask } else { bytes[index] &= ~mask }
        }
    }

    public static func dashboard(language: String, right: String) -> OLED {
        render { context in
            text(language, in: CGRect(x: 5, y: 0, width: 35, height: 40), size: 17, context: context)
            context.fill(CGRect(x: 44, y: 9, width: 1, height: 22))
            text(right, in: CGRect(x: 49, y: 0, width: 75, height: 40), size: 17, context: context)
        }
    }

    public static func wave(at time: Double) -> OLED {
        var frame = OLED()
        for x in 0..<width {
            for band in 0..<3 {
                let phase = Double(x) * 0.09 + time * 2 + Double(band)
                let y = 19 + Int(10 * sin(phase) + 6 * cos(phase * 0.4 - time))
                frame[x, y] = true
                frame[x, y + 1] = true
            }
        }
        return frame
    }

    public static func image(at url: URL) throws -> OLED {
        try images(at: url)[0]
    }

    public static func images(at url: URL) throws -> [OLED] {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetCount(source) > 0 else { throw CocoaError(.fileReadCorruptFile) }
        return try (0..<min(120, CGImageSourceGetCount(source))).map { try image(source, index: $0) }
    }

    private static func image(_ source: CGImageSource, index: Int) throws -> OLED {
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 512
        ] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, index, options) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let scale = min(128.0 / Double(image.width), 40.0 / Double(image.height))
        if scale > 1 {
            // Rasterize at native resolution first. Core Graphics can smear a
            // single-row image across the entire destination when scaling up.
            let original = render { context in
                context.draw(image, in: CGRect(x: 0, y: Self.height - image.height,
                                               width: image.width, height: image.height))
            }
            var fitted = OLED()
            let w = min(Self.width, max(1, Int((Double(image.width) * scale).rounded())))
            let h = min(Self.height, max(1, Int((Double(image.height) * scale).rounded())))
            for y in 0..<h {
                for x in 0..<w {
                    fitted[(Self.width - w) / 2 + x, (Self.height - h) / 2 + y] =
                        original[x * image.width / w, y * image.height / h]
                }
            }
            return fitted
        }
        return render { context in
            let width = Double(image.width) * scale
            let height = Double(image.height) * scale
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: (128 - width) / 2, y: (40 - height) / 2,
                                           width: width, height: height))
        }
    }

    private static func render(_ draw: (CGContext) -> Void) -> OLED {
        var pixels = [UInt8](repeating: 0, count: width * height)
        return pixels.withUnsafeMutableBytes { buffer in
            var frame = OLED()
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width,
                                          space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return frame }
            context.setFillColor(gray: 1, alpha: 1)
            draw(context)
            for y in 0..<height {
                for x in 0..<width where buffer[y * width + x] >= 128 {
                    frame[x, y] = true
                }
            }
            return frame
        }
    }

    private static func text(_ value: String, in box: CGRect, size: CGFloat, context: CGContext) {
        let value = String(value.prefix(32))
        guard !value.isEmpty else { return }
        func line(_ size: CGFloat) -> CTLine {
            let font = CTFontCreateWithName("Menlo-Bold" as CFString, size, nil)
            return CTLineCreateWithAttributedString(NSAttributedString(string: value, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1)
            ]))
        }
        let naturalWidth = CTLineGetTypographicBounds(line(size), nil, nil, nil)
        let fitted = line(max(8, min(size, size * box.width / max(1, naturalWidth))))
        let bounds = CTLineGetBoundsWithOptions(fitted, .useGlyphPathBounds)
        context.saveGState()
        context.clip(to: box)
        context.textPosition = CGPoint(x: floor(box.midX - bounds.midX), y: floor(box.midY - bounds.midY))
        CTLineDraw(fitted, context)
        context.restoreGState()
    }
}

public enum InputLanguage {
    public static func label(languages: [String], overrides: [String: String], sourceID: String) -> String {
        if let label = overrides[sourceID], !label.isEmpty { return String(label.prefix(4)) }
        let code = languages.first?.split(whereSeparator: { $0 == "-" || $0 == "_" }).first?.lowercased()
        switch code {
        case "uk": return "UA"
        case "ru": return "RU"
        case "en": return "EN"
        default: return code.map { String($0.prefix(3)).uppercased() } ?? "–"
        }
    }
}
