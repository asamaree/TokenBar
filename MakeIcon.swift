import Cocoa
@main struct Maker {
 static func main() throws {
    for variant in ["TokenBar","Light","Dark","Mono"] {
    var icons = Data()
    var types = ["icp4","ic11","icp5","ic12","ic07","ic13","ic08","ic14","ic09","ic10"]
    func chunk(_ name:String,_ data:Data) -> Data {
        var length = UInt32(data.count+8).bigEndian
        return Data(name.utf8) + Data(bytes:&length,count:4) + data
    }
    for size in [16,32,128,256,512] {
        for scale in [1,2] {
            let n = size*scale
            let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:bitmap)
            let t = NSAffineTransform()
            t.scale(by:CGFloat(n)/1024)
            t.concat()
            let tile = NSBezierPath(roundedRect:NSRect(x:100,y:100,width:824,height:824),xRadius:192,yRadius:192)
            switch variant {
            case "Light": NSColor(srgbRed:0.92,green:0.97,blue:1,alpha:1).setFill(); tile.fill()
            case "Dark": NSColor(srgbRed:0.04,green:0.09,blue:0.18,alpha:1).setFill(); tile.fill()
            case "Mono": NSColor(white:0.16,alpha:1).setFill(); tile.fill()
            default: NSGradient(starting:NSColor(red:0.04,green:0.12,blue:0.35,alpha:1),ending:NSColor(red:0.04,green:0.64,blue:0.79,alpha:1))!.draw(in:tile,angle:65)
            }
            tokenMark(NSRect(x:202,y:224,width:620,height:620),template:false,variant:variant)
            NSGraphicsContext.restoreGraphicsState()
            icons.append(chunk(types.removeFirst(),bitmap.representation(using:.png,properties:[:])!))
        }
    }
    try chunk("icns",icons).write(to:URL(fileURLWithPath:".build/TokenBar.app/Contents/Resources/\(variant).icns"))
    }
 }
}
