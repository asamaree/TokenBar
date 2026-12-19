import SwiftUI
import Charts

struct Dashboard: View {
    @ObservedObject var monitor: Monitor
    private var rule: some View {
        Rectangle().fill(Color(nsColor:.labelColor).opacity(0.105)).frame(height:0.75)
    }
    private var heading: Font { .system(size:12,weight:.semibold) }
    private var detail: Color { Color(nsColor:.labelColor).opacity(0.56) }
    @Environment(\.accessibilityReduceMotion) var reduce
    func tint(_ p:Int) -> Color { p < 15 ? .red : p < 30 ? .orange : .blue }
    func section(_ w:Window) -> some View {
        let now = Date().timeIntervalSince1970
        let points = monitor.points.filter { $0.minutes == w.window_minutes }
        let reset = Date(timeIntervalSince1970:w.resets_at)
        let budget = min(100,max(0,(w.resets_at-now)/(Double(w.window_minutes)*60)*100))
        return VStack(alignment:.leading,spacing:7) {
            HStack {
                Text(w.name).font(heading).foregroundStyle(detail)
                Spacer()
                Text(w.barText).contentTransition(.numericText()).animation(reduce ? nil : .easeInOut(duration:0.22),value:w.percent).font(.system(size:13)).foregroundStyle((w.percent ?? 100) < 30 ? tint(w.percent ?? 100) : Color.primary)
            }
            if let p = w.percent {
                GeometryReader { geo in
                    ZStack(alignment:.leading) {
                        Capsule().fill(Color(nsColor:.labelColor).opacity(0.105))
                        Capsule().fill(tint(p)).frame(width:geo.size.width*Double(p)/100).animation(reduce ? nil : .easeOut(duration:0.22),value:p)
                        Rectangle().fill(Color(nsColor:.labelColor).opacity(0.48)).frame(width:1,height:6).offset(x:(geo.size.width-2)*budget/100)
                    }
                }.frame(height:6).help("The tick marks the percentage of time remaining in this cycle.").accessibilityHidden(true)
                HStack {
                    Text(Double(p) < budget-2 ? "Above steady pace" : "Within steady pace")
                    Spacer()
                    Text("Resets "+(Calendar.current.isDateInToday(reset) ? reset.formatted(date:.omitted,time:.shortened) : reset.formatted(.dateTime.weekday().hour().minute())))
                }.font(.system(size:12)).foregroundStyle(Color(nsColor:.labelColor).opacity(0.67))
                let outlook = monitor.snapshot.error == nil ? prediction(points,now:now) : Prediction(message:"Waiting for fresh usage")
                Text(outlook.message).font(.system(size:13))
                    .help(w.window_minutes >= 1440 ? "Estimate based on the last day." : "Estimate based on the last hour.")
                HStack {
                    if !monitor.isStale {
                        Text("Safe pace " + safeRate(left:p,untilReset:w.resets_at-now))
                            .help("Remaining percentage points divided by hours to reset. For the last hour, use at most the remaining balance.")
                    }
                    Spacer()
                    if let confidence = outlook.confidence {
                        Text(confidence + " confidence")
                            .help("Based on how much history is available and how steady your usage has been.")
                    }
                }.font(.caption).foregroundStyle(.secondary)
                if !monitor.isStale && spike(points) != nil {
                    Label("Unusually fast usage",systemImage:"bolt.fill").foregroundStyle(.orange).font(.callout)
                }
            } else { Text("Use Codex for a new reading.").foregroundStyle(.secondary) }
        }
    }
    var body: some View {
        VStack(spacing:9) {
            HStack {
                Text("TokenBar").font(.system(size:13,weight:.bold)).foregroundStyle(Color(nsColor:.labelColor))
                if let plan = monitor.sample?.limits.planName {
                    Text(plan).font(.caption.weight(.medium)).padding(.horizontal,7).padding(.vertical,3)
                        .background(.quaternary,in:Capsule()).help(monitor.snapshot.current.title)
                }
                Spacer()
                HStack(spacing:2) {
                    PanelAction(title:"Refresh",symbol:"arrow.clockwise") { monitor.manualRefresh() }.frame(width:27,height:24)
                    PanelAction(title:"Quit TokenBar",symbol:"power") { monitor.quit() }.frame(width:27,height:24)
                }.frame(width:56,height:24)
            }.buttonStyle(.borderless).frame(height:24)
            rule
            if let first = monitor.windows.first {
                section(first)
                if monitor.windows.count > 1 { rule; section(monitor.windows[1]) }
            } else {
                Label(monitor.snapshot.status,systemImage:monitor.snapshot.error == nil ? "clock" : "exclamationmark.triangle")
                    .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                Button("Open Diagnostics…") { monitor.showDiagnostics() }.buttonStyle(.link)
            }
            rule
            HStack {
                Text("Remaining · 24h").font(heading).foregroundStyle(detail)
                Spacer()
                if monitor.windows.count > 1 {
                    Picker("Usage limit",selection:$monitor.chartMinutes) {
                        ForEach(monitor.windows,id:\.window_minutes) { window in
                            Text(window.name).tag(window.window_minutes)
                        }
                    }.labelsHidden().pickerStyle(.menu).buttonStyle(.borderless).controlSize(.regular).fixedSize().help("Choose the limit shown in the chart")
                } else if let window = monitor.windows.first {
                    Text(window.name)
                }
            }
            let end = Date()
            let start = end.addingTimeInterval(-86400)
            let minutes = monitor.chartMinutes
            let data = monitor.points.filter { $0.minutes == minutes && $0.time >= start.timeIntervalSince1970 && $0.time <= end.timeIntervalSince1970 }
            if data.isEmpty { Text(monitor.busy ? "Checking local usage…" : "No readings in the last 24 hours").foregroundStyle(.secondary).frame(height:96) }
            else {
                Chart(data,id:\.time) { point in
                    PointMark(x:.value("Date",Date(timeIntervalSince1970:point.time)),y:.value("Remaining",point.left))
                        .symbolSize(7).foregroundStyle(tint(point.left))
                }.chartYScale(domain:0...100).chartXScale(domain:start...end)
                .chartXAxis { AxisMarks(values:.automatic(desiredCount:4)) { value in
                    AxisGridLine(stroke:StrokeStyle(lineWidth:0.5)).foregroundStyle(Color.secondary.opacity(0.25))
                    AxisValueLabel { if let date = value.as(Date.self) {
                        Text(date,format:.dateTime.hour().minute())
                    }}
                }}
                .chartYAxis { AxisMarks(values:[0,50,100]) { value in
                    AxisGridLine(stroke:StrokeStyle(lineWidth:0.5)).foregroundStyle(Color.secondary.opacity(0.25))
                    AxisValueLabel { Text("\(value.as(Int.self) ?? 0)%") }
                }}.chartOverlay { proxy in
                    GeometryReader { geo in
                        if let frame = proxy.plotFrame {
                            let plot = geo[frame]
                            Rectangle().fill(.clear).contentShape(Rectangle())
                                .onContinuousHover { phase in
                                    guard case .active(let location) = phase, plot.contains(location),
                                          let date:Date = proxy.value(atX:location.x-plot.minX) else {
                                        monitor.inspected = nil
                                        return
                                    }
                                    let t = date.timeIntervalSince1970
                                    let nearest = data.min { abs($0.time-t) < abs($1.time-t) }
                                    if monitor.inspected?.time != nearest?.time { monitor.inspected = nearest }
                                }
                            if let p = monitor.inspected, p.minutes == monitor.chartMinutes,
                               let x = proxy.position(forX:Date(timeIntervalSince1970:p.time)) {
                                Rectangle().fill(.secondary).frame(width:1,height:plot.height)
                                    .position(x:plot.minX+x,y:plot.midY).allowsHitTesting(false)
                            }
                        }
                    }
                }.frame(height:96).animation(reduce ? nil : .easeInOut(duration:0.2),value:monitor.chartMinutes)

            }
            rule
            HStack {
                if let message = monitor.refreshMessage { Text(message) }
                else if let p = monitor.inspected, p.minutes == monitor.chartMinutes {
                    Text("\(p.left)% at \(Date(timeIntervalSince1970:p.time),style:.time)").monospacedDigit()
                } else if let error = monitor.snapshot.error { Text(error).foregroundStyle(.orange) }
                else if let time = monitor.sample?.time {
                    Image(systemName:monitor.isStale ? "clock.badge.exclamationmark" : "checkmark.circle.fill")
                        .foregroundStyle(monitor.isStale ? Color.orange : Color.green).accessibilityHidden(true)
                    Text(monitor.isStale ? "Stale · \(time,style:.relative) ago" : "Last reading \(time,style:.relative) ago")
                        .help("Send a Codex prompt to generate a new reading.")
                }
                Spacer()
            }.font(.system(size:12)).foregroundStyle(Color(nsColor:.labelColor).opacity(0.67))
            rule
            PanelAction(title:"Usage Analytics…",leading:true) { monitor.showAnalytics() }
                .frame(maxWidth:.infinity).frame(height:28).padding(.horizontal,-8).padding(.vertical,-4)
            PanelAction(title:"TokenBar Settings…",leading:true) { monitor.showSettings() }
                .frame(maxWidth:.infinity).frame(height:28).padding(.horizontal,-8).padding(.vertical,-4)
        }.font(Font(NSFont.menuFont(ofSize:13))).foregroundStyle(Color(nsColor:.labelColor)).padding(.horizontal,14).padding(.vertical,9).frame(width:308)
            .animation(reduce ? nil : .easeInOut(duration:0.2),value:monitor.snapshot.active)
    }
}

final class DropPanel:NSPanel {
    override var canBecomeKey:Bool { true }
    override func cancelOperation(_ sender: Any?) { (delegate as? Monitor)?.closePanel() }
}
struct PanelBody: View {
    @ObservedObject var monitor: Monitor
    let height: CGFloat
    var body: some View {
        ViewThatFits(in:.vertical) {
            Dashboard(monitor:monitor).fixedSize(horizontal:false,vertical:true)
            ScrollView { Dashboard(monitor:monitor) }
        }.frame(width:308,height:height,alignment:.top)
    }
}

struct PanelAction: NSViewRepresentable {
    let title: String
    var symbol: String? = nil
    var leading = false
    let perform: () -> Void
    final class Handler: NSObject {
        var action: () -> Void
        init(_ action:@escaping () -> Void) { self.action = action }
        @objc func run(_ sender:NSButton) {
            action()
        }
    }
    func makeCoordinator() -> Handler { Handler(perform) }
    func makeNSView(context:Context) -> NSButton {
        let button = ActionButton(frame:.zero)
        button.title = title
        button.target = context.coordinator
        button.action = #selector(Handler.run(_:))
        button.bezelStyle = .accessoryBarAction
        button.setButtonType(.momentaryPushIn)
        button.isBordered = false
        button.focusRingType = .default
        button.setContentHuggingPriority(.defaultLow,for:.horizontal)
        button.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        button.font = .systemFont(ofSize:13)
        button.identifier = NSUserInterfaceItemIdentifier(title)
        button.alignment = leading ? .left : .center
        button.contentTintColor = leading ? .labelColor : .secondaryLabelColor
        if let symbol {
            button.image = NSImage(systemSymbolName:symbol,accessibilityDescription:title)?.withSymbolConfiguration(.init(pointSize:13,weight:.regular))
            button.imagePosition = .imageOnly
            button.imageScaling = .scaleProportionallyDown
            button.toolTip = title
        }
        button.setAccessibilityLabel(title)
        return button
    }
    func updateNSView(_ view:NSButton,context:Context) { context.coordinator.action = perform }
}

// Keep the shadow outside the hit-test area and glass sampling region.
final class PanelShadow: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let edge = NSBezierPath(roundedRect:bounds.insetBy(dx:44,dy:44),xRadius:17,yRadius:17)
        let clip = NSBezierPath(rect:bounds)
        clip.append(edge)
        clip.windingRule = .evenOdd
        clip.addClip()
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 21
        shadow.shadowOffset = NSSize(width:0,height:-10)
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.20)
        shadow.set()
        NSColor.black.setFill()
        edge.fill()
    }
}

final class MenuSelection: NSView {
    override func hitTest(_ point:NSPoint) -> NSView? { nil }
    override func draw(_ rect:NSRect) {
        let r = bounds
        let dark = effectiveAppearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua
        (dark ? NSColor(srgbRed:0.60,green:0.79,blue:1,alpha:0.19) :
            NSColor(srgbRed:0.20,green:0.32,blue:0.48,alpha:0.13)).setFill()
        NSBezierPath(roundedRect:r,xRadius:r.height/2,yRadius:r.height/2).fill()
    }
}

final class ActionButton: NSButton {
    private var tracking:NSTrackingArea?
    private var hovered = false { didSet { needsDisplay = true } }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect:.zero,options:[.activeAlways,.mouseEnteredAndExited,.inVisibleRect],owner:self)
        tracking = area
        addTrackingArea(area)
    }
    override func mouseEntered(with event:NSEvent) { hovered = true }
    override func mouseExited(with event:NSEvent) { hovered = false }
    override func draw(_ rect:NSRect) {
        let icon = imagePosition == .imageOnly
        if hovered || isHighlighted {
            NSColor.labelColor.withAlphaComponent(isHighlighted ? 0.15 : 0.075).setFill()
            let radius:CGFloat = icon ? 13 : 8
            NSBezierPath(roundedRect:bounds,xRadius:radius,yRadius:radius).fill()
        }
        if icon { super.draw(rect) }
        else {
            let text = NSAttributedString(string:title,attributes:[.font:NSFont.menuFont(ofSize:13),.foregroundColor:NSColor.labelColor])
            text.draw(at:NSPoint(x:8,y:round((bounds.height-text.size().height)/2)))
        }
    }
}
