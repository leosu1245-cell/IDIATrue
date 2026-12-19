import Foundation
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
guard let mark = NSImage(contentsOfFile:"Resources/IDIA.svg") else { fatalError("No IDIA artwork") }
for side in [16,32,128,256,512] {
    for factor in [1,2] {
        let size = side * factor
        let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:size,pixelsHigh:size,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        bitmap.size = NSSize(width:size,height:size)
        let ctx = NSGraphicsContext(bitmapImageRep:bitmap)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        ctx.imageInterpolation = .high
        let box = NSRect(origin:.zero,size:bitmap.size)
        let inset = CGFloat(size)*0.086
        let shadow = NSShadow()
        shadow.shadowOffset = NSSize(width:0,height:-CGFloat(size)*0.018)
        shadow.shadowBlurRadius = CGFloat(size)*0.03
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.23)
        shadow.set()
        mark.draw(in:box.insetBy(dx:inset,dy:inset),from:.zero,operation:.sourceOver,fraction:1)
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(side)x\(side)" + (factor == 2 ? "@2x":"") + ".png"
        try bitmap.representation(using:.png,properties:[:])!.write(to:out.appendingPathComponent(name))
    }
}
