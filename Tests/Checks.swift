import SwiftUI
import Foundation

func testWatch() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
    defer { try? FileManager.default.removeItem(at:root) }
    var events = 0
    let watcher = SessionWatcher { events += 1 }
    precondition(watcher.start(root:root))
    try Data("test".utf8).write(to:root.appendingPathComponent("event.jsonl"))
    withExtendedLifetime(watcher) { RunLoop.main.run(until:Date().addingTimeInterval(6)) }
    precondition(events > 0)
    print("File event received")
    let file = root.appendingPathComponent("event.jsonl")
    let handle = try FileHandle(forWritingTo:file)
    defer { try? handle.close() }
    var writes = 0
    let direct = SessionWatcher { writes += 1 }
    direct.follow([1:file])
    try handle.seekToEnd()
    try handle.write(contentsOf:Data("append".utf8))
    withExtendedLifetime(direct) { RunLoop.main.run(until:Date().addingTimeInterval(3)) }
    precondition(writes > 0)
    print("Append received while file was still open")
}

func testIndex() throws {
    let fm = FileManager.default
    let scratch = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let root = scratch.appendingPathComponent("sessions")
    let cache = scratch.appendingPathComponent("test.sqlite")
    let a = root.appendingPathComponent("one.jsonl")
    let b = root.appendingPathComponent("two.jsonl")
    let iso = ISO8601DateFormatter()
    let now = Date()
    func header(_ owner:String) -> String {
        "{\"type\":\"session_meta\",\"payload\":{\"creator_account_id\":\"\(owner)\",\"creator_user_id\":\"private-user\"}}\n"
    }
    func record(_ seconds:Double,_ plan:String,_ total:Int,_ minutes:Int = 10080) -> String {
        let stamp = iso.string(from:now.addingTimeInterval(seconds))
        return """
        {"timestamp":"\(stamp)","payload":{"type":"token_count","info":{"total_token_usage":{"total_tokens":\(total)}},"rate_limits":{"limit_id":"codex","primary":{"window_minutes":\(minutes),"used_percent":20,"resets_at":\(now.timeIntervalSince1970+6000)},"plan_type":"\(plan)"}}}

        """
    }
    func append(_ text:String) throws {
        let f = try FileHandle(forWritingTo:a)
        defer { try? f.close() }
        try f.seekToEnd()
        try f.write(contentsOf:Data(text.utf8))
    }
    defer { try? fm.removeItem(at:scratch) }
    let index = SessionIndex(root:root,cache:cache)
    precondition(index.scan().error != nil)
    try fm.createDirectory(at:root,withIntermediateDirectories:true)
    try (header("private-account")+record(-50,"pro",50)).write(to:a,atomically:true,encoding:.utf8)
    try (header("other")+record(-40,"pro",30)).write(to:b,atomically:true,encoding:.utf8)
    let cold = index.scan()
    precondition(cold.profiles.count == 2 && cold.current.rows.map(\.tokens) == [30] && cold.persistent)
    let warm = SessionIndex(root:root,cache:cache).scan()
    precondition(warm.bytesRead == 0 && warm.current.rows.count == 1)
    let noLimit = record(-35,"pro",60).replacingOccurrences(of:"\"primary\"",with:"\"unknown\"")
    try append(noLimit)
    precondition(index.scan().profiles.values.flatMap(\.rows).count == 3)
    let next = record(-30,"pro",65)
    try append(String(next.dropLast()))
    precondition(index.scan().active == cold.active)
    try append("\n")
    let returned = index.scan()
    precondition(returned.bytesRead == next.utf8.count && returned.current.rows.map(\.tokens) == [50,10,5])
    precondition(returned.current.history.points.count == 2)
    try append("{\"rate_limits\":oops}\n"+record(-20,"plus",80,300))
    let changed = index.scan()
    precondition(changed.skipped == 1 && changed.active.hasPrefix("session-") && changed.current.rows.map(\.tokens) == [15])
    precondition(changed.current.history.points.map(\.minutes) == [300])
    let bytes = try Data(contentsOf:cache)
    for text in ["private-account","private-user",a.path] { precondition(bytes.range(of:Data(text.utf8)) == nil) }
    try fm.removeItem(at:b)
    try (header("replacement")+record(-10,"plus",33)).write(to:a,atomically:true,encoding:.utf8)
    let latest = index.scan()
    precondition(latest.profiles.count == 1 && latest.current.rows.map(\.tokens) == [33])
    precondition(index.scan(rebuild:true).bytesRead > 0)
    precondition(safeRate(left:50,untilReset:7200) == "25.0%/h")
    precondition(safeRate(left:50,untilReset:0) == "—")
    let t = now.timeIntervalSince1970
    let points = (0...12).map { Point(time:t-3600+Double($0)*300,reset:t+3600,left:98-$0,minutes:300) }
    precondition(prediction(points,now:t).confidence == "High")
    precondition(prediction(points,now:t+1000).confidence == nil)
    let prefs = Preferences()
    precondition(prefs.issueURL == nil)
    prefs.subject = "A + B & C"
    prefs.details = "What happens?\n#test"
    let components = URLComponents(url:prefs.issueURL!,resolvingAgainstBaseURL:false)!
    precondition(components.host == "github.com" && components.path == "/asamaree/TokenBar/issues/new")
    precondition(components.queryItems?.first?.value == "[Bug] "+prefs.subject)
    print("Index, account switching, incremental reads, cache privacy, forecasts and feedback passed")
}

func screenshots() throws {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    defaults.register(defaults:["firstDay":2,"levels":[20,10,5],"compact":1,"scroll":true,"style":0,"display":0])
    let monitor = Monitor()
    let now = Date()
    let t = now.timeIntervalSince1970
    var demo = Profile()
    demo.title = "Account 1 · Plus"
    for i in (0...288).reversed() {
        let date = now.addingTimeInterval(-Double(i)*300)
        let cycle = (i+34)/60
        let n = 59 - (i+34)%60
        let spent = min(95,Double(n)*[1.2,0.8,1.55,0.65,1.35,1.0][cycle])
        let first = Window(used_percent:spent,resets_at:t+Double(35-cycle*60)*300,window_minutes:300)
        let weekly = Window(used_percent:42-Double(i)*0.07,resets_at:t+3*86400+18000,window_minutes:10080)
        demo.history.append(Sample(time:date,limits:Limits(limit_id:"codex",primary:first,secondary:weekly,plan_type:"plus")))
    }
    for i in 0..<336 {
        let date = now.addingTimeInterval(-Double(i)*3600)
        let hour = Calendar.current.component(.hour,from:date)
        guard (8...19).contains(hour) else { continue }
        demo.rows.append(UsageRow(time:date,model:["gpt-5","gpt-5-mini","gpt-5-codex"][i%3],tokens:(i*3979 % 12500+2100)*(i/24%4+1)))
    }
    monitor.snapshot = IndexSnapshot(profiles:["demo":demo],active:"demo",files:8,persistent:true,checked:now)
    monitor.watching = true
    let prefs = Preferences()
    func capture<V:View>(_ root:V,_ name:String,_ dark:Bool = false) throws {
        let view = NSHostingView(rootView:root.background(Color(nsColor:.windowBackgroundColor)).environment(\.colorScheme,dark ? .dark : .light))
        let window = NSWindow(contentRect:.zero,styleMask:.borderless,backing:.buffered,defer:false)
        window.appearance = NSAppearance(named:dark ? .darkAqua : .aqua)
        window.contentView = view
        window.setContentSize(view.fittingSize)
        window.layoutIfNeeded()
        RunLoop.current.run(until:Date().addingTimeInterval(0.25))
        view.layoutSubtreeIfNeeded()
        let bitmap = view.bitmapImageRepForCachingDisplay(in:view.bounds)!
        view.cacheDisplay(in:view.bounds,to:bitmap)
        let url = URL(fileURLWithPath:name+".png")
        try bitmap.representation(using:.png,properties:[:])!.write(to:url)
        print(name,view.bounds.size)
    }
    try capture(Dashboard(monitor:monitor),"docs/panel")
    try capture(Insights(monitor:monitor,store:monitor.usage),"docs/analytics")
    prefs.page = 3
    prefs.appearance = 2
    monitor.presentSettings(prefs)
    try renderSettings(monitor.settings,to:"docs/settings")
}

private func renderSettings(_ window:NSWindow,to path:String) throws {
    window.layoutIfNeeded()
    RunLoop.current.run(until:Date().addingTimeInterval(0.35))
    let view = window.contentView!.superview!
    view.layoutSubtreeIfNeeded()
    let bitmap = view.bitmapImageRepForCachingDisplay(in:view.bounds)!
    view.cacheDisplay(in:view.bounds,to:bitmap)
    try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:path+".png"))
}

func testSettings() throws {
    let domain = "local.ali.TokenBar.Checks"
    precondition(Bundle.main.bundleIdentifier == domain)
    let original = defaults.persistentDomain(forName:domain) ?? [:]
    defer { defaults.setPersistentDomain(original,forName:domain) }
    defaults.removePersistentDomain(forName:domain)
    defaults.register(defaults:["fromHour":22,"toHour":8,"appearance":0])
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    defaults.register(defaults:["firstDay":2,"levels":[20,10,5],"compact":1,"scroll":true,"style":0,"display":0])
    let monitor = Monitor()
    let now = Date()
    let weekly = Window(used_percent:19,resets_at:now.timeIntervalSince1970+245000,window_minutes:10080)
    var demo = Profile()
    demo.title = "Account 1 · Pro Lite"
    demo.history.append(Sample(time:now,limits:Limits(limit_id:"codex",primary:weekly,secondary:nil,plan_type:"prolite")))
    monitor.snapshot = IndexSnapshot(profiles:["sample":demo],active:"sample",files:8,persistent:true,checked:now)
    let prefs = Preferences()
    prefs.page = 1
    let window = monitor.settings
    monitor.presentSettings(prefs)
    // Order the window for every open so AppKit sends a fresh close notification.
    window.alphaValue = 0
    window.ignoresMouseEvents = true
    window.orderBack(nil)
    let split = window.contentViewController as! SettingsController
    func scheme(_ appearance:NSAppearance) -> NSAppearance.Name {
        appearance.bestMatch(from:[.aqua,.darkAqua])!
    }
    let system = scheme(app.effectiveAppearance)
    precondition(SettingsPage.matching("dark").map(\.id) == [3])
    precondition(SettingsPage.matching("no such setting").isEmpty)
    prefs.navigate(3)
    split.goBack()
    precondition(prefs.page == 1 && window.title == "General")
    split.goForward()
    precondition(prefs.page == 3 && window.title == "Appearance")
    for (index,theme) in [2,0,1,2,1,0].enumerated() {
        prefs.appearance = theme
        try renderSettings(window,to:".build/theme\(index)")
        let expected = theme == 0 ? system : (theme == 2 ? .darkAqua : .aqua)
        print("Theme",theme,"expected",expected,"app",scheme(app.effectiveAppearance),"window",scheme(window.effectiveAppearance))
        precondition(defaults.integer(forKey:"appearance") == theme)
        precondition(scheme(app.effectiveAppearance) == expected)
        precondition(scheme(window.effectiveAppearance) == expected)
        for controller in split.children { precondition(scheme(controller.view.effectiveAppearance) == expected) }
    }
    print("Sidebar and detail",split.children.map { $0.view.frame },window.contentLayoutRect)
    for page in [1,2,4,5,6] {
        prefs.navigate(page)
        try renderSettings(window,to:".build/settings\(page)")
    }
    prefs.style = 3
    prefs.compact = 2
    prefs.scroll = false
    prefs.firstDay = 4
    prefs.variant = 1
    monitor.setMode(3)
    prefs.levels = "18, 7"
    prefs.levels = "18, 7,"
    precondition(defaults.array(forKey:"levels") as? [Int] == [18,7])
    prefs.levels = "18, 7, 3"
    prefs.quiet = true
    prefs.from = 8
    precondition(defaults.integer(forKey:"fromHour") == 22)
    prefs.from = 20
    prefs.to = 9
    prefs.cooldown = 30
    prefs.resets = true
    prefs.predict = true
    prefs.spikes = true
    prefs.sounds = true
    prefs.appearance = 2
    precondition(!monitor.requestingAlerts && !monitor.alertsEnabled)
    precondition(defaults.object(forKey:"setupComplete") == nil)
    precondition(defaults.integer(forKey:"display") == 3)
    precondition(window.isVisible)
    window.close()
    precondition(scheme(app.effectiveAppearance) == .darkAqua)
    let saved = Preferences()
    precondition(saved.style == 3 && saved.compact == 2 && !saved.scroll)
    precondition(saved.variant == 1 && saved.firstDay == 4 && saved.appearance == 2)
    precondition(saved.quiet && saved.from == 20 && saved.to == 9)
    precondition(saved.parsed == [18,7,3] && saved.cooldown == 30)
    precondition(saved.resets && saved.predict && saved.spikes && saved.sounds)
    saved.page = 3
    monitor.presentSettings(saved)
    window.orderBack(nil)
    precondition(scheme(app.effectiveAppearance) == .darkAqua)
    saved.appearance = 0
    try renderSettings(window,to:".build/reopened")
    precondition(scheme(window.effectiveAppearance) == system)
    window.close()
    precondition(scheme(app.effectiveAppearance) == system && Preferences().appearance == 0)
    print("Automatic persistence, validation and permission isolation passed")
    saved.welcome = true
    saved.page = 0
    monitor.presentSettings(saved)
    try renderSettings(window,to:".build/welcome")
    window.close()
    print("Settings appearance, navigation, dismissal and reopening passed")
}
