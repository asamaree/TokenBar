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
    for page in [1,2,3,4,5,6] {
        let model = Preferences()
        model.page = page
        if page == 3 { model.appearance = 2 }
        try capture(Setup(model:model,monitor:monitor),page == 3 ? "docs/settings" : ".build/page\(page)",page == 3)
    }
    prefs.page = 0
    prefs.welcome = true
    try capture(Setup(model:prefs,monitor:monitor),".build/welcome")
}
