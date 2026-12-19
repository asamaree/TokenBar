import SwiftUI
import UserNotifications
import ServiceManagement
import Cocoa

struct Window: Codable {
    let used_percent: Double
    let resets_at: Double
    let window_minutes: Int
    var percent: Int? {
        if resets_at <= Date().timeIntervalSince1970 { return nil }
        return Int(max(0,min(100,100-used_percent)).rounded())
    }
    var remaining: String {
        percent.map { "\($0)%" } ?? "—"
    }
    var barText: String {
        let seconds = resets_at - Date().timeIntervalSince1970
        guard seconds > 0 else { return "—" }
        return remaining + " · " + countdown(seconds)
    }
    var name: String {
        switch window_minutes {
        case 300: return "5-hour"
        case 10080: return "Weekly"
        default: return "\(window_minutes) min"
        }
    }
}
struct Limits: Codable {
    let limit_id: String?
    let primary: Window
    let secondary: Window?
    var plan_type: String? = nil

    var windows: [Window] {
        guard let secondary, secondary.window_minutes != primary.window_minutes else { return [primary] }
        return [primary, secondary]
    }
    func chartWindow(preferred: Int?) -> Window {
        windows.first { $0.window_minutes == preferred } ?? primary
    }
}
struct Sample {
    let time: Date
    let limits: Limits
}
final class Monitor: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate, ObservableObject {
    @Published var inspected: Point?
    @Published private var preferredChartMinutes: Int?
    @Published var snapshot = IndexSnapshot()
    @Published var watching = false
    var readings: LimitHistory { snapshot.current.history }
    private let index = SessionIndex(cache:SessionIndex.cacheURL)
    private let worker = DispatchQueue(label:"local.ali.TokenBar.index",qos:.utility)
    private lazy var watcher = SessionWatcher { [weak self] in self?.refresh() }
    private var needsScan = false
    private var rebuild = false
    var isStale: Bool {
        guard let sample else { return true }
        return snapshot.error != nil || Date().timeIntervalSince(sample.time) > 900 || windows.allSatisfy { $0.percent == nil }
    }
    func applyAppearance(_ preview:Int? = nil) {
        // Keep all hosts, native controls and backgrounds on the same appearance.
        switch preview ?? defaults.integer(forKey:"appearance") {
        case 1: NSApp.appearance = NSAppearance(named:.aqua)
        case 2: NSApp.appearance = NSAppearance(named:.darkAqua)
        default: NSApp.appearance = nil
        }
    }
    var sample: Sample? { readings.sample }
    var points: [Point] { readings.points }
    var windows: [Window] { sample?.limits.windows ?? [] }
    var chartMinutes: Int {
        get { sample?.limits.chartWindow(preferred:preferredChartMinutes).window_minutes ?? 0 }
        set {
            inspected = nil
            preferredChartMinutes = newValue
        }
    }
    let usage = UsageStore()
    let distribution = Distribution()
    lazy var analytics:NSWindow = {
        let w = NSWindow(contentRect:NSRect(x:0,y:0,width:780,height:658),styleMask:[.titled,.closable,.miniaturizable],backing:.buffered,defer:false)
        w.isReleasedWhenClosed = false
        w.title = "TokenBar Analytics"
        w.center()
        return w
    }()
    @objc func showAnalytics() {
        if panel.isVisible { closePanel() }
        usage.hovered = nil
        refresh()
        analytics.contentView = NSHostingView(rootView:Insights(monitor:self,store:usage))
        NSApp.activate(ignoringOtherApps:true)
        analytics.makeKeyAndOrderFront(nil)
    }
    var scrollDistance:CGFloat = 0
    var lastScroll = 0.0
    var gestureUsed = false
    func scroll(_ event:NSEvent) {
        guard windows.count > 1, event.momentumPhase.isEmpty else { return }
        if event.phase.contains(.began) || event.timestamp-lastScroll > 0.35 {
            gestureUsed = false
            scrollDistance = 0
        }
        lastScroll = event.timestamp
        guard !gestureUsed else { return }
        scrollDistance += event.scrollingDeltaY
        if abs(scrollDistance) >= (event.hasPreciseScrollingDeltas ? 14 : 1) {
            gestureUsed = true
            setMode((mode+(scrollDistance > 0 ? 1 : 3))%4)
        }
    }
    func application(_ application:NSApplication, open urls:[URL]) {
        for url in urls where url.scheme == "tokenbar" {

            switch url.host {
            case "analytics": showAnalytics()
            case "settings": showSettings()
            case "usage": if !panel.isVisible { togglePanel() }
            default: break
            }
        }
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool) -> Bool {
        if !flag { showAnalytics() }
        return true
    }
    var focused = 0
    func pickLimit() {
        guard windows.count > 1 else { focused = 0; return }
        focused = mode == 3 ? smartChoice(sample,points,now:Date().timeIntervalSince1970) : mode
    }
    func updateIcon() {
        let variant = defaults.integer(forKey:"variant")
        let name = ["TokenBar","Light","Dark","Mono"][variant]
        if let file = Bundle.main.url(forResource:name,withExtension:"icns"),let image = NSImage(contentsOf:file) {
            NSApp.applicationIconImage = image
        }
    }
    let alerts = Alerts()
    lazy var panel: NSPanel = {
        let p = DropPanel(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        p.isReleasedWhenClosed = false
        p.isMovable = false
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = false
        p.acceptsMouseMovedEvents = true
        p.level = .popUpMenu
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.transient,.moveToActiveSpace,.fullScreenAuxiliary]
        p.delegate = self
        return p
    }()
    let selection = MenuSelection(frame:.zero)
    lazy var shade: NSPanel = {
        let w = NSPanel(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.ignoresMouseEvents = true
        w.hasShadow = false
        w.hidesOnDeactivate = false
        w.level = .popUpMenu
        w.collectionBehavior = [.transient,.moveToActiveSpace,.fullScreenAuxiliary]
        return w
    }()
    var outside: Any?
    var localClick: Any?
    var fadeID = 0
    func closePanel() {
        fadeID += 1
        let current = fadeID
        guard panel.isVisible, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { finishClose(); return }
        panel.ignoresMouseEvents = true
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.11
            panel.animator().alphaValue = 0
            shade.animator().alphaValue = 0
        } completionHandler: {
            if current == self.fadeID { self.finishClose() }
        }
    }
    func finishClose() {
        if let outside { NSEvent.removeMonitor(outside); self.outside = nil }
        if let localClick { NSEvent.removeMonitor(localClick); self.localClick = nil }
        selection.removeFromSuperview()
        panel.removeChildWindow(shade)
        shade.orderOut(nil)
        status.button?.highlight(false)
        panel.orderOut(nil)
        panel.ignoresMouseEvents = false
        panel.contentView = nil
        inspected = nil
    }
    func windowDidResignKey(_ notification: Notification) {
        if panel.isVisible && !panel.frame.contains(NSEvent.mouseLocation) && status.button?.window?.frame.contains(NSEvent.mouseLocation) != true { closePanel() }
    }
    func showPanel(_ button:NSStatusBarButton) {
        guard let window = button.window, let screen = window.screen ?? NSScreen.main else { return }
        let anchor = window.convertToScreen(button.convert(button.bounds,to:nil))
        let visible = screen.visibleFrame
        let top = min(visible.maxY,anchor.minY)-2
        let measure = NSHostingView(rootView:Dashboard(monitor:self))
        let height = min(sample == nil ? 490 : ceil(measure.fittingSize.height)+1,top-visible.minY-8)
        guard height > 0 else { return }
        let width:CGFloat = 308
        let x = min(max(visible.minX+6,anchor.midX-width/2),visible.maxX-width-6)
        let frame = NSRect(x:x.rounded(),y:top-height,width:width,height:height)
        let bg = NSGlassEffectView(frame:NSRect(origin:.zero,size:frame.size))
        bg.style = .regular
        bg.cornerRadius = 17
        bg.wantsLayer = true
        bg.layer?.cornerRadius = 17
        bg.layer?.cornerCurve = .continuous
        bg.layer?.masksToBounds = true
        let host = NSHostingView(rootView:PanelBody(monitor:self,height:height))
        host.sizingOptions = []
        host.safeAreaRegions = []
        host.frame = bg.bounds
        host.autoresizingMask = [.width,.height]
        bg.contentView = host
        panel.setFrame(frame,display:false)
        panel.contentView = bg
        bg.layoutSubtreeIfNeeded()
        let animate = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        panel.alphaValue = animate ? 0 : 1
        shade.alphaValue = panel.alphaValue
        panel.makeKeyAndOrderFront(nil)
        let shadowFrame = frame.insetBy(dx:-44,dy:-44)
        shade.setFrame(shadowFrame,display:false)
        shade.contentView = PanelShadow(frame:NSRect(origin:.zero,size:shadowFrame.size))
        panel.addChildWindow(shade,ordered:.below)
        shade.order(.below,relativeTo:panel.windowNumber)
        if animate {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.16
                panel.animator().alphaValue = 1
                shade.animator().alphaValue = 1
            }
        }
        if let container = window.contentView {
            selection.frame = NSRect(x:0,y:container.bounds.midY-12,width:container.bounds.width,height:24)
            selection.autoresizingMask = [.width,.minYMargin,.maxYMargin]
            container.addSubview(selection,positioned:.below,relativeTo:nil)
        }
        let events:NSEvent.EventTypeMask = [.leftMouseDown,.rightMouseDown,.otherMouseDown]
        outside = NSEvent.addGlobalMonitorForEvents(matching:events) { [weak self] _ in self?.closePanel() }
        localClick = NSEvent.addLocalMonitorForEvents(matching:events) { [weak self] event in
            if let self, event.window !== self.panel, event.window !== self.status.button?.window,
               event.window?.parent !== self.panel, event.window?.level.rawValue ?? 0 < self.panel.level.rawValue { self.closePanel() }
            return event
        }
    }

    @objc func togglePanel() {
        guard let button = status.button else { return }
        if NSApp.currentEvent?.type == .rightMouseUp {
            closePanel()
            menu.popUp(positioning:nil,at:NSPoint(x:0,y:button.bounds.minY),in:button)
        } else if panel.isVisible { closePanel() }
        else {
            refresh()
            showPanel(button)
        }
    }
    let status = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
    let menu = NSMenu()
    @Published var busy = false
    @Published var mode = UserDefaults.standard.integer(forKey:"display")
    @Published var alertsEnabled = defaults.bool(forKey:"alerts")
    @Published var requestingAlerts = false
    let login = SMAppService.mainApp
    lazy var settings:NSWindow = {
        let w = NSWindow(contentRect:NSRect(x:0,y:0,width:740,height:625),
                         styleMask:[.titled,.closable,.resizable,.miniaturizable,.fullSizeContentView],
                         backing:.buffered,defer:false)
        w.isReleasedWhenClosed = false
        w.delegate = self
        w.toolbarStyle = .unified
        w.titlebarSeparatorStyle = .none
        w.center()
        return w
    }()
    func setup(_ welcome:Bool, page:Int = 1) {
        if panel.isVisible { closePanel() }
        if !welcome, settings.isVisible, let controller = settings.contentViewController as? SettingsController {
            if page != 1 { controller.model.navigate(page) }
        } else {
            let prefs = Preferences()
            prefs.welcome = welcome
            prefs.page = welcome ? 0 : page
            presentSettings(prefs)
        }
        NSApp.activate(ignoringOtherApps:true)
        settings.makeKeyAndOrderFront(nil)
    }
    func presentSettings(_ prefs:Preferences) {
        let frame = settings.frame
        settings.toolbar = nil
        settings.appearance = nil
        settings.title = "Welcome to TokenBar"
        settings.subtitle = ""
        prefs.monitor = self
        applyAppearance(prefs.appearance)
        if prefs.welcome {
            let host = NSHostingController(rootView:Setup(model:prefs,monitor:self))
            host.sizingOptions = []
            settings.contentViewController = host
        } else {
            let controller = SettingsController(model:prefs,monitor:self)
            settings.contentViewController = controller
            controller.attach(to:settings)
        }
        settings.minSize = NSSize(width:706,height:520)
        settings.setFrame(frame,display:true)
        if let controller = settings.contentViewController as? SettingsController {
            settings.layoutIfNeeded()
            controller.splitView.setPosition(232,ofDividerAt:0)
        }
    }
    @objc func showSettings() { setup(false) }
    @objc func showDiagnostics() { setup(false,page:5) }
    @objc func showFeedback() { setup(false,page:6) }
    func start() {
        applyAppearance()
        let main = NSMenu()
        let edit = NSMenu(title:"Edit")
        let editItem = main.addItem(withTitle:"Edit",action:nil,keyEquivalent:"")
        editItem.submenu = edit
        for (title,action,key) in [("Undo","undo:","z"),("Cut","cut:","x"),("Copy","copy:","c"),("Paste","paste:","v"),("Select All","selectAll:","a")] {
            edit.addItem(withTitle:title,action:NSSelectorFromString(action),keyEquivalent:key)
        }
        NSApp.mainMenu = main
        status.button?.imagePosition = .imageLeading
        status.button?.font = .menuBarFont(ofSize: 0)
        let legacy = [20,10,5].filter { defaults.object(forKey:"level\($0)") == nil || defaults.bool(forKey:"level\($0)") }
        defaults.register(defaults:["levels":legacy,"resets":true,"style":defaults.bool(forKey:"hideTime") ? 1 : 0,"predict":true,"spikes":true,"sounds":true,"cooldown":15,"fromHour":22,"toHour":8])
        status.button?.target = self
        status.button?.action = #selector(togglePanel)
        status.button?.sendAction(on:[.leftMouseUp,.rightMouseUp])
        NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
            guard let self, event.window === self.panel, self.panel.isVisible,
                  event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command else { return event }
            switch event.charactersIgnoringModifiers {
            case "r": self.manualRefresh()
            case ",": self.showSettings()
            case "1": self.showAnalytics()
            case "w": self.closePanel()
            default: return event
            }
            return nil
        }
        defaults.register(defaults:["firstDay":Calendar.current.firstWeekday,"scroll":true,"compact":1])
        if defaults.integer(forKey:"variant") != 0 { updateIcon() }
        NSEvent.addLocalMonitorForEvents(matching:.scrollWheel) { [weak self] event in
            guard let self,defaults.bool(forKey:"scroll"),event.window === self.status.button?.window else { return event }
            self.scroll(event)
            return nil
        }
        let clock = Timer(timeInterval:1,repeats:true) { _ in
            let now = Date().timeIntervalSince1970
            let nearReset = self.windows.contains { $0.resets_at-now <= 61 && $0.resets_at-now > -2 }
            if nearReset || Int(now) % 30 == 0 {
                self.pickLimit()
                self.render()
                if self.panel.isVisible { self.objectWillChange.send() }
            }
        }
        RunLoop.main.add(clock,forMode:.common)
        menu.delegate = self
        indexActions()
        render()
        refresh()
        let fallback = Timer.scheduledTimer(withTimeInterval:90,repeats:true) { _ in self.refresh() }
        fallback.tolerance = 10
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(refresh),name:NSWorkspace.didWakeNotification,object:nil)
    }
    @Published var refreshMessage:String?
    var requestID = 0
    var manualPending = false
    func manualRefresh() {
        requestID += 1
        manualPending = true
        refreshMessage = "Checking local usage…"
        refresh()
    }
    func rebuildCache() {
        rebuild = true
        manualRefresh()
    }
    @objc func refresh() {
        if busy { needsScan = true; return }
        busy = true
        let reset = rebuild
        rebuild = false
        let active = watcher.start(root:sessionRoot)
        if active != watching { watching = active }
        worker.async { [self] in
            let result = index.scan(rebuild:reset)
            DispatchQueue.main.async { [self] in
                busy = false
                watcher.follow(result.recentFiles)
                if manualPending && !needsScan {
                    manualPending = false
                    let id = requestID
                    refreshMessage = result.error ?? (result.current.history.sample == nil ? result.status :
                        (result.current.history.sample?.time == sample?.time ? "Checked · No new reading" : "Updated from Codex"))
                    DispatchQueue.main.asyncAfter(deadline:.now()+2.5) {
                        if self.requestID == id { self.refreshMessage = nil }
                    }
                }
                let changed = result.active != snapshot.active || result.current.history.sample?.limits.planName != sample?.limits.planName
                if result.error != nil && result.profiles.isEmpty && sample != nil {
                    snapshot.error = result.error
                    snapshot.checked = result.checked
                } else {
                    if changed || reset { inspected = nil }
                    snapshot = result
                    if let selected = usage.selected, result.profiles[selected] == nil { usage.selected = nil }
                    alerts.selectProfile(result.active)
                    alerts.update(sample?.points ?? [],history:points)
                }
                pickLimit()
                render()
                if needsScan { needsScan = false; refresh() }
            }
        }
    }
    func render() {
        let first = sample?.limits.primary
        let second = sample?.limits.secondary
        let selected = focused == 1 ? second : first
        let format = defaults.integer(forKey:"style")
        let compact = defaults.integer(forKey:"compact")
        guard let button = status.button else { return }
        func display(_ w:Window?) -> String {
            guard let w else { return "—" }
            if format == 4 { return countdown(w.resets_at-Date().timeIntervalSince1970) }
            return [1,3].contains(format) ? w.remaining : w.barText
        }
        let both = mode == 2 && windows.count > 1
        let smart = mode == 3 && windows.count > 1
        let label = selected?.window_minutes == 10080 ? "W" : "5h"
        let prefix = smart ? label+" " : ""
        let full = both ? display(first)+"  |  "+display(second) : prefix+display(selected)
        let screen = button.window?.screen ?? NSScreen.main
        let span = screen?.auxiliaryTopRightArea?.width ?? screen?.frame.width ?? 1440
        let width = (full as NSString).size(withAttributes:[.font:NSFont.menuBarFont(ofSize:0)]).width+44
        let crowded = (screen?.auxiliaryTopRightArea != nil ? span < width+320 : span < 1300 && width > 120) || (button.window?.frame.minX ?? 999) < (screen?.frame.minX ?? 0)+420
        let small = compact == 2 || (compact == 1 && crowded)
        let icons = format < 3
        button.image = icons ? statusIcon(selected?.percent) : nil
        button.imagePosition = format == 2 ? .imageOnly : icons ? .imageLeading : .noImage
        var short = both ? (first?.remaining ?? "—")+" | "+(second?.remaining ?? "—") : prefix+(selected?.remaining ?? "—")
        if format == 4 { short = full }
        let title = format == 2 ? "" : (icons ? " " : "")+(small ? short : full)
        if button.title != title { button.title = title }
        status.length = ceil(button.intrinsicContentSize.width)+6
        let summary = windows.map { $0.name+" "+$0.barText }.joined(separator:" · ")
        let hint = windows.count > 1 && defaults.bool(forKey:"scroll") ? "\nScroll to switch limits" : ""
        let freshness = isStale ? (sample == nil ? snapshot.status : "Last known usage · Open Codex for a fresh reading") : snapshot.current.title
        button.setAccessibilityLabel("TokenBar " + freshness + " " + summary)
        button.toolTip = freshness + "\n" + (smart ? "Smart · "+label+" selected\n" : "")+summary+hint
    }
    func menuNeedsUpdate(_ menu:NSMenu) {
        menu.removeAllItems()
        func row(_ title:String,_ action:Selector? = nil) -> NSMenuItem {
            let item = menu.addItem(withTitle:title,action:action,keyEquivalent:"")
            item.target = self
            return item
        }
        _ = row("Codex  ·  Usage remaining")
        if let sample {
            for w in [sample.limits.primary,sample.limits.secondary].compactMap({$0}) {
                menu.addItem(.separator())
                _ = row(w.name + "     " + (w.remaining == "—" ? "Awaiting update" : w.remaining + " left"))
                let reset = Date(timeIntervalSince1970:w.resets_at)
                _ = row(reset > Date() ? "Resets " + reset.formatted(date:.abbreviated,time:.shortened) : "Use Codex for a new reading")
            }
            menu.addItem(.separator())
            _ = row("Last reading  " + sample.time.formatted(date:.abbreviated,time:.shortened))
        } else { _ = row(busy ? "Checking local usage…" : "No reading yet. Send a Codex prompt.") }
        menu.addItem(.separator())
        if windows.count > 1 {
            let choices = NSMenu()
            row("Menu bar display").submenu = choices
            for (index,title) in [windows[0].name,windows[1].name,"Both  ·  \(windows[0].name) first","Smart"].enumerated() {
                let item = choices.addItem(withTitle:title,action:#selector(selectMode(_:)),keyEquivalent:"")
                item.target = self
                item.tag = index
                item.state = mode == index ? .on : .off
            }
        }
        _ = row("Analytics…",#selector(showAnalytics))
        _ = row("Refresh",#selector(refresh))
        _ = row("Diagnostics…",#selector(showDiagnostics))
        _ = row("Send Feedback…",#selector(showFeedback))
        _ = row("About TokenBar",#selector(aboutApp))
        _ = row("Check for Updates…",#selector(updateApp))
        row("Settings…",#selector(showSettings)).keyEquivalent = ","
        row("Quit TokenBar",#selector(quit)).keyEquivalent = "q"
    }
    @objc func selectMode(_ item:NSMenuItem) {
        setMode(item.tag)
    }
    func setMode(_ index:Int) {
        mode = index
        pickLimit()
        UserDefaults.standard.set(mode,forKey:"display")
        render()
    }
    @objc func quit() { NSApplication.shared.terminate(nil) }
}
@main struct TokenBar { static func main() {
#if DEVELOPMENT
if CommandLine.arguments.contains("--test-watch") { try! testWatch(); exit(0) }
if CommandLine.arguments.contains("--test-index") { try! testIndex(); exit(0) }
if CommandLine.arguments.contains("--test-settings") { try! testSettings(); exit(0) }
if CommandLine.arguments.contains("--screenshots") { try! screenshots(); exit(0) }
#endif
if CommandLine.arguments.contains("--test-smart") {
    precondition(countdown(59)=="59s" && countdown(60)=="1m" && countdown(3600)=="1h 0m" && countdown(0)=="—")
    let instant = Date().timeIntervalSince1970
    let mock = Sample(time:.now,limits:Limits(limit_id:"codex",primary:Window(used_percent:30,resets_at:instant+5000,window_minutes:300),secondary:Window(used_percent:80,resets_at:instant+25000,window_minutes:10080)))
    precondition(smartChoice(mock,[],now:instant)==1)
    let weekly = Limits(limit_id:"codex",primary:mock.limits.secondary!,secondary:nil,plan_type:"prolite")
    let single = Sample(time:mock.time.addingTimeInterval(1),limits:weekly)
    precondition(weekly.windows.count == 1 && weekly.chartWindow(preferred:300).window_minutes == 10080)
    precondition(mock.limits.chartWindow(preferred:nil).window_minutes == 300)
    precondition(mock.limits.chartWindow(preferred:10080).window_minutes == 10080)
    var past = LimitHistory()
    past.append(mock)
    let switched = past.append(single)
    precondition(switched && past.points.map(\.minutes) == [10080])
    past.append(Sample(time:mock.time.addingTimeInterval(2),limits:weekly))
    precondition(past.points.count == 2)
    past.append(Sample(time:mock.time.addingTimeInterval(3),limits:mock.limits))
    precondition(past.points.map(\.minutes) == [300,10080])
    let mockHistory = (0...2).map { i in Point(time:instant-Double(2-i)*600,reset:instant+5000,left:100-15*i,minutes:300) }
    precondition(smartChoice(mock,mockHistory,now:instant)==0)
    precondition(Pace(mockHistory,now:instant).speed == "Learning")
    let report = SessionIndex().scan()
    let rows = report.current.rows
    print("tokens",rows.count,Set(rows.map{$0.model}).count)

    let now = Date().timeIntervalSince1970
    func test(_ left:Int) -> [Point] {
        [0,1,2].map { i in Point(time:now-1200+Double(i)*600,reset:now+3600,left:left+10-i*5,minutes:300) }
    }
    precondition(crossing(previous:22,current:9,levels:[20,10,5]) == 10)
    precondition(crossing(previous:10,current:10,levels:[20,10,5]) == nil)
    precondition(forecast(test(10),now:now).hasPrefix("May"))
    precondition(forecast(test(80),now:now).hasPrefix("On track"))
    precondition(forecast(test(80),now:now+1000).contains("fresh"))
    precondition(isQuiet(23,22,8) && isQuiet(0,22,8) && !isQuiet(8,22,8) && isQuiet(10,9,17))
    precondition(prediction(test(10),now:now).exhaustion == now+1200)
    var spikes:[Point] = []
    for h in (0...6).reversed() {
        let t = now - Double(h*3600)
        spikes.append(Point(time:t-2400,reset:t+3600,left:90,minutes:300))
        spikes.append(Point(time:t,reset:t+3600,left:h == 0 ? 11 : 85,minutes:300))
    }
    precondition(spike(spikes) == 79 && spike(Array(spikes.suffix(4))) == nil)
    let prefs = Preferences()
    prefs.levels = "15, 5, 15"
    precondition(prefs.parsed == [15,5])
    prefs.levels = "100, 0"
    precondition(prefs.parsed == nil)
    let data = report.current.history.points
    print(data.count,"readings")
    for n in Set(data.map(\.minutes)).sorted() { print(n,forecast(data.filter{$0.minutes == n},now:now)) }
    exit(0)
}
if CommandLine.arguments.contains("--check") {
    let report = SessionIndex().scan()
    guard let reading = report.current.history.sample else { print(report.status); exit(1) }
    print(report.current.title, report.files, "files",report.skipped,"skipped")
    print(reading.time,reading.limits.windows.map { $0.name+" "+$0.barText }.joined(separator:" | "))
    exit(0)
}
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let monitor = Monitor()
app.delegate = monitor
monitor.start()
if !defaults.bool(forKey:"setupComplete") {
    if monitor.login.status == .enabled || defaults.object(forKey:"display") != nil || defaults.object(forKey:"alerts") != nil {
        defaults.set(true,forKey:"setupComplete")
    } else { monitor.setup(true) }
}
monitor.distribution.start(defaults.bool(forKey:"setupComplete") && !monitor.settings.isVisible)
app.run()
}}
