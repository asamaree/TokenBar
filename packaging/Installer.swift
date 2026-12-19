import Cocoa
for scale in [1,2] {
    let b = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:580*scale,pixelsHigh:340*scale,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:b)
    let t = NSAffineTransform()
    t.scale(by:CGFloat(scale))
    t.concat()
    NSGradient(starting:NSColor(srgbRed:0.93,green:0.98,blue:1,alpha:1),ending:.white)!.draw(in:NSRect(x:0,y:0,width:580,height:340),angle:90)
    func center(_ text:String,_ y:Int,_ size:CGFloat,_ bold:Bool) {
        let s = NSAttributedString(string:text,attributes:[.font:NSFont.systemFont(ofSize:size,weight:bold ? .bold : .regular),.foregroundColor:NSColor(srgbRed:0.06,green:0.18,blue:0.35,alpha:1)])
        s.draw(at:NSPoint(x:(580-s.size().width)/2,y:CGFloat(y)))
    }
    center("Install TokenBar",270,26,true)
    center("Drag TokenBar into Applications, then open it from there.",240,14,false)
    center("Apple Silicon   ·   macOS 26 or later",24,12,false)
    let arrow = NSBezierPath()
    arrow.move(to:NSPoint(x:256,y:154))
    arrow.line(to:NSPoint(x:322,y:154))
    arrow.move(to:NSPoint(x:307,y:169))
    arrow.line(to:NSPoint(x:322,y:154))
    arrow.line(to:NSPoint(x:307,y:139))
    arrow.lineWidth=4
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    NSColor(srgbRed:0.1,green:0.55,blue:0.74,alpha:1).setStroke()
    arrow.stroke()
    try b.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:scale==1 ? ".build/install.png" : ".build/install@2x.png"))
}
