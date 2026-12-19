import CoreGraphics
import Foundation
import IDIACore
import ImageIO
import PDFKit
import UniformTypeIdentifiers
import Vision

struct ImageContent: Sendable {
    struct Region: Sendable {
        let range: NSRange
        let bounds: CGRect
    }
    static var warning: String {
        localized("OCR 可能漏识别。选中项目将遮盖所在整行，请检查导出图像。", "OCR can miss text. Selected matches cover their whole recognized line. Check the output visually.")
    }
    let data: Data
    let regions: [Region]

    init(data: Data, text: inout String) throws {
        self.data = data
        regions = try Self.recognize(Self.decode(data), text: &text)
    }

    static func recognize(_ image: CGImage, text: inout String, excluding native: String = "") throws -> [Region] {
        try Task.checkCancellation()
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US", "zh-Hans", "zh-Hant"]
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        let observations = request.results ?? []
        var regions: [Region] = []
        for item in observations {
            guard let candidate = item.topCandidates(1).first, !candidate.string.isEmpty,
                  !native.contains(candidate.string) else { continue }
            let box = VNImageRectForNormalizedRect(item.boundingBox, image.width, image.height)
            let range = appendPart(candidate.string, to: &text)
            regions.append(Region(range: range, bounds: box))
        }
        return regions
    }

    private static func decode(_ data: Data) throws -> CGImage {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) == 1,
              let typeID = CGImageSourceGetType(source),
              ["public.png", "public.jpeg", "public.heic", "public.heif", "public.tiff", "org.webmproject.webp"].contains(typeID as String),
              let meta = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
              let w = meta[kCGImagePropertyPixelWidth as String] as? Int,
              let h = meta[kCGImagePropertyPixelHeight as String] as? Int,
              w > 0, h > 0 else { throw DocumentError.damaged }
        guard max(w,h) <= 32_000, w * h <= 40_000_000 else { throw DocumentError.tooLarge }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: max(w, h),
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { throw DocumentError.damaged }
        return image
    }

    static func bitmap(_ rect: CGRect) throws -> CGContext {
        guard let ctx = CGContext(data: nil, width: Int(rect.width), height: Int(rect.height),
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw DocumentError.cannotRender }
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(rect)
        return ctx
    }

    static func cover(_ bounds: CGRect, in ctx: CGContext) throws {
        let image = CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height)
        guard !bounds.isEmpty, bounds.intersects(image) else { throw DocumentError.cannotRender }
        let padding = max(3, bounds.height * 0.16)
        ctx.setFillColor(red: 0.075, green: 0.12, blue: 0.24, alpha: 1)
        ctx.fill(bounds.insetBy(dx: -padding, dy: -padding).integral.intersection(image))
    }

    func replacing(_ findings: [Finding], format: UTType = .png) throws -> Data {
        let image = try Self.decode(data)
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let ctx = try Self.bitmap(rect)
        ctx.draw(image, in: rect)
        for region in regions where findings.contains(where: { NSIntersectionRange(region.range, $0.range).length > 0 }) {
            try Self.cover(region.bounds, in: ctx)
        }
        let output = NSMutableData()
        guard let rendered = ctx.makeImage(),
              let writer = CGImageDestinationCreateWithData(output, format.identifier as CFString, 1, nil)
        else { throw DocumentError.cannotRender }
        CGImageDestinationAddImage(writer, rendered, nil)
        guard CGImageDestinationFinalize(writer) else { throw DocumentError.cannotRender }
        return output as Data
    }
}

struct PDFContent: Sendable {
    struct Page: Sendable {
        let textRange: NSRange
        let regions: [ImageContent.Region]
        let size: CGSize
        let pixels: CGRect
    }

    let data: Data
    let text: String
    let warnings: [String]
    let pages: [Page]

    init(data: Data) throws {
        self.data = data
        guard let pdf = PDFDocument(data: data), !pdf.isLocked, pdf.pageCount > 0 else { throw DocumentError.damaged }
        guard pdf.pageCount <= 500 else { throw DocumentError.tooLarge }
        var text = "", pages: [Page] = [], blank = false, usedOCR = false
        for index in 0..<pdf.pageCount {
            try Task.checkCancellation()
            let item = try autoreleasepool { () throws -> Page in
                guard let page = pdf.page(at: index), let ref = page.pageRef else { throw DocumentError.damaged }
                let crop = ref.getBoxRect(.cropBox)
                let size = page.rotation % 180 == 0 ? crop.size : CGSize(width: crop.height, height: crop.width)
                guard size.width.isFinite, size.height.isFinite, size.width >= 1, size.height >= 1,
                      max(size.width, size.height) <= 14_400 else { throw DocumentError.tooLarge }
                let scale = min(2.5, 4096 / max(size.width, size.height))
                let pixels = CGRect(x: 0, y: 0, width: ceil(size.width * scale), height: ceil(size.height * scale))
                let native = page.string ?? ""
                let range = appendPart(native, to: &text)
                var regions: [ImageContent.Region] = []
                let empty = native.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                if empty || Self.containsXObjects(ref) {
                    usedOCR = true
                    let (ctx, _) = try Self.render(ref, pixels: pixels)
                    guard let image = ctx.makeImage() else { throw DocumentError.cannotRender }
                    regions = try ImageContent.recognize(image, text: &text, excluding: native)
                    if empty && regions.isEmpty { blank = true }
                }
                return Page(textRange: range, regions: regions, size: size, pixels: pixels)
            }
            pages.append(item)
        }
        self.pages = pages
        self.text = text
        var warnings = [localized("副本将转成图像 PDF，移除文字层、链接、批注和表单。", "Output is a raster PDF without searchable text, links, annotations or forms.")]
        if usedOCR { warnings.append(ImageContent.warning) }
        if blank { warnings.append(localized("部分页面未提取到文字，请手动检查。", "Some pages yielded no readable text. Check them manually.")) }
        self.warnings = warnings
    }

    private static func containsXObjects(_ page: CGPDFPage) -> Bool {
        var resources: CGPDFDictionaryRef?
        var xObjects: CGPDFDictionaryRef?
        guard let dict = page.dictionary, CGPDFDictionaryGetDictionary(dict, "Resources", &resources),
              let resources, CGPDFDictionaryGetDictionary(resources, "XObject", &xObjects),
              let xObjects else { return false }
        return CGPDFDictionaryGetCount(xObjects) > 0
    }

    private static func render(_ ref: CGPDFPage, pixels: CGRect) throws -> (CGContext, CGAffineTransform) {
        let ctx = try ImageContent.bitmap(pixels)
        let transform = ref.getDrawingTransform(.cropBox, rect: pixels, rotate: 0, preserveAspectRatio: true)
        ctx.saveGState()
        ctx.concatenate(transform)
        ctx.drawPDFPage(ref)
        ctx.restoreGState()
        return (ctx, transform)
    }

    func replacing(_ findings: [Finding]) throws -> Data {
        let output = NSMutableData()
        guard let pdf = PDFDocument(data: data), let sink = CGDataConsumer(data: output),
              let writer = CGContext(consumer: sink, mediaBox: nil, nil) else { throw DocumentError.cannotRender }
        for (index, item) in pages.enumerated() {
            try Task.checkCancellation()
            try autoreleasepool {
                guard let page = pdf.page(at: index), let ref = page.pageRef else { throw DocumentError.damaged }
                let (ctx, transform) = try Self.render(ref, pixels: item.pixels)
                for f in findings {
                    let intersection = NSIntersectionRange(item.textRange, f.range)
                    if intersection.length > 0 {
                        let local = NSRange(location: intersection.location - item.textRange.location, length: intersection.length)
                        guard let selection = page.selection(for: local) else { throw DocumentError.cannotRender }
                        let lines = selection.selectionsByLine()
                        for span in lines.isEmpty ? [selection] : lines {
                            try ImageContent.cover(span.bounds(for: page).applying(transform), in: ctx)
                        }
                    }
                }
                for region in item.regions where findings.contains(where: { NSIntersectionRange(region.range, $0.range).length > 0 }) {
                    try ImageContent.cover(region.bounds, in: ctx)
                }
                guard let image = ctx.makeImage() else { throw DocumentError.cannotRender }
                var box = CGRect(origin: .zero, size: item.size)
                writer.beginPage(mediaBox: &box)
                writer.draw(image, in: box)
                writer.endPage()
            }
            guard output.length <= 500 * 1024 * 1024 else { throw DocumentError.tooLarge }
        }
        writer.closePDF()
        guard let check = PDFDocument(data: output as Data), check.pageCount == pages.count else { throw DocumentError.cannotRender }
        return output as Data
    }
}
