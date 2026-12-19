import Cocoa
func lowUsage(_ percent: Int?) -> Bool { (percent ?? 100) < 30 }
func tokenMark(_ rect: NSRect, template: Bool, percent: Int? = nil,variant:String = "TokenBar") {
    let n = rect.width
    let center = NSPoint(x:rect.midX,y:rect.midY)
    let warning = template && lowUsage(percent)
    let ink = template ? (warning ? NSColor.labelColor : NSColor.black) : (variant == "Light" ? NSColor.systemBlue : NSColor.white)
    func stroke(_ a: CGFloat, _ b: CGFloat, _ color: NSColor) {
        let arc = NSBezierPath()
        arc.appendArc(withCenter:center,radius:n*0.422,startAngle:a,endAngle:b,clockwise:true)
        arc.lineWidth = n*0.11
        arc.lineCapStyle = .round
        color.setStroke()
        arc.stroke()
    }
    if template {
        stroke(225, -45, ink.withAlphaComponent(0.25))
        if let percent, percent > 0 {
            stroke(225, 225 - 270 * CGFloat(percent) / 100, warning ? (percent < 15 ? .systemRed : .systemOrange) : ink)
        } else if percent == 0 {
            stroke(225, 224.9, .systemRed) // Keep a red endpoint when empty.
        }
    } else {
        stroke(135,45,ink)
        stroke(15,-45,variant == "Mono" ? .white : NSColor(red:0.31,green:1,blue:0.85,alpha:1))
        stroke(225,135,ink)
    }
    let side = n * 0.2812
    let square = NSBezierPath(roundedRect:NSRect(x:-side/2,y:-side/2,width:side,height:side),xRadius:side*0.12,yRadius:side*0.12)
    var transform = AffineTransform()
    transform.translate(x:center.x,y:center.y)
    transform.rotate(byDegrees:45)
    square.transform(using:transform)
    ink.setFill()
    square.fill()
}
func statusIcon(_ percent: Int?) -> NSImage {
    let icon = NSImage(size:NSSize(width:18,height:18),flipped:false) { rect in
        tokenMark(rect,template:true,percent:percent)
        return true
    }
    icon.isTemplate = !lowUsage(percent)
    icon.accessibilityDescription = "Codex usage"
    return icon
}
