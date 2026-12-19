import Foundation
import IDIACore
import zlib

/// The encrypted envelope is never interpreted as executable content. Office uses a
/// private XML part, PNG an ancillary chunk, and PDF comments preceding startxref.
public enum RecoveryAttachment {
    private static let part = "customXml/idia-v2.xml"
    private static let pngType = Data("idIa".utf8)
    private static let pdfStart = Data("\n%IDIA2-BEGIN\n%".utf8)
    private static let pdfEnd = Data("\n%IDIA2-END\n".utf8)
    private static let header = "<recovery xmlns=\"https://idia.cc/recovery/v2\">"
    private static let footer = "</recovery>"
    public static let supported = ["docx","xlsx","pdf","png","txt","md","log"]

    public static func attach(_ blob: Data, to file: Data, ext: String) throws -> Data {
        var result = file
        switch ext {
        case "docx","xlsx":
            var archive = try OfficeArchive(file)
            archive.entries.removeAll { $0.name == part }
            archive.entries.append(.init(name:part,data:Data((header + blob.base64EncodedString() + footer).utf8)))
            guard let index = archive.entries.firstIndex(where: { $0.name == "[Content_Types].xml" }),
                  var types = String(data: archive.entries[index].data, encoding:.utf8) else { throw VaultError.invalid }
            if !types.contains("Extension=\"xml\"") && !types.contains("/"+part) {
                guard let end = types.range(of:"</Types>") else { throw VaultError.invalid }
                types.insert(contentsOf:"<Override PartName=\"/\(part)\" ContentType=\"application/xml\"/>", at:end.lowerBound)
                archive.entries[index].data = Data(types.utf8)
            }
            result = try archive.encoded()
        case "png":
            guard file.count >= 20, file.suffix(8).prefix(4) == Data("IEND".utf8), blob.count < Int(UInt32.max) else { throw VaultError.invalid }
            var size = UInt32(blob.count).bigEndian
            var chunk = pngType + blob
            var crc = chunk.withUnsafeBytes { UInt32(crc32(0,$0.bindMemory(to:UInt8.self).baseAddress,UInt32(chunk.count))).bigEndian }
            withUnsafeBytes(of:&crc) { chunk.append(contentsOf:$0) }
            withUnsafeBytes(of:&size) { chunk.insert(contentsOf:$0, at:0) }
            result.insert(contentsOf:chunk, at:file.count-12)
        case "pdf":
            guard let whereTo = file.range(of:Data("startxref".utf8),options:.backwards) else { throw VaultError.invalid }
            let raw = blob.base64EncodedData()
            var block = pdfStart
            for i in stride(from:0,to:raw.count,by:192) {
                if i > 0 { block.append(contentsOf:[10,37]) }
                block.append(raw[i..<min(i+192,raw.count)])
            }
            block.append(pdfEnd)
            result.insert(contentsOf:block, at:whereTo.lowerBound)
        case "txt","md","log":
            let encoding: String.Encoding = file.starts(with:[0xff,0xfe]) || file.starts(with:[0xfe,0xff]) ? .utf16 : .utf8
            guard let text = String(data:file,encoding:encoding), let data = Recovery.wrap(text,blob:blob).data(using:encoding) else { throw VaultError.invalid }
            result = data
        default: throw DocumentError.unsupported
        }
        guard result.count <= 500 * 1024 * 1024, try extract(result,ext:ext) == blob else { throw VaultError.invalid }
        return result
    }

    public static func extract(_ data: Data, ext: String) throws -> Data {
        switch ext {
        case "docx","xlsx":
            guard let xml = try OfficeArchive(data).entries.first(where:{ $0.name == part })?.data,
                  let string = String(data:xml,encoding:.utf8), string.hasPrefix(header), string.hasSuffix(footer),
                  let blob = Data(base64Encoded:String(string.dropFirst(header.count).dropLast(footer.count))) else { throw VaultError.invalid }
            return blob
        case "pdf":
            guard let start = data.range(of:pdfStart,options:.backwards),
                  let end = data.range(of:pdfEnd,options:[],in:start.upperBound..<data.count),
                  let blob = Data(base64Encoded:data[start.upperBound..<end.lowerBound],options:.ignoreUnknownCharacters) else { throw VaultError.invalid }
            return blob
        case "png":
            var offset = 8
            while offset + 12 <= data.count {
                let size = data[offset..<(offset+4)].reduce(0) { ($0 << 8) | Int($1) }
                guard offset+12+size <= data.count else { throw VaultError.invalid }
                if data[(offset+4)..<(offset+8)] == pngType { return data.subdata(in:(offset+8)..<(offset+8+size)) }
                offset += 12+size
            }
            throw VaultError.invalid
        default:
            let encoding: String.Encoding = data.starts(with:[0xff,0xfe]) || data.starts(with:[0xfe,0xff]) ? .utf16 : .utf8
            guard let text = String(data:data,encoding:encoding) else { throw VaultError.invalid }
            return try Recovery.extract(text)
        }
    }
}
