import Cocoa
import UserNotifications

struct Point {
    let time: Double
    let reset: Double
    let left: Int
    let minutes: Int
}
extension Sample {
    var points: [Point] {
        limits.windows.compactMap { w in
            guard w.resets_at > time.timeIntervalSince1970 else { return nil }
            return Point(time:time.timeIntervalSince1970,reset:w.resets_at,left:Int(max(0,min(100,100-w.used_percent)).rounded()),minutes:w.window_minutes)
        }
    }
}

// A weekly reading can belong to either a single-limit or a dual-limit plan.
// Keep only the current uninterrupted run, even after switching back.
struct LimitHistory {
    private(set) var sample: Sample?
    private(set) var points = [Point]()
    private var plan: String?
    private var lastSwitch: Date?

    private func matches(_ limits: Limits) -> Bool {
        guard let sample else { return true }
        if let plan, let next = limits.plan_type, plan != next { return false }
        return Set(sample.limits.windows.map(\.window_minutes)) == Set(limits.windows.map(\.window_minutes))
    }

    @discardableResult
    mutating func append(_ value: Sample) -> Bool {
        if let sample, value.time < sample.time { return false }
        let changed = !matches(value.limits)
        if changed {
            points.removeAll()
            plan = nil
            lastSwitch = value.time
        } else if sample?.time == value.time { return false }
        plan = value.limits.plan_type ?? plan
        sample = value
        let cutoff = value.time.timeIntervalSince1970 - 30*86400
        if let first = points.first, first.time < cutoff {
            points.removeAll { $0.time < cutoff }
        }
        points += value.points
        return changed
    }

    // The background scan can finish after the first live refresh.
    mutating func mergeHistory(_ past: LimitHistory) {
        guard let last = past.sample else { return }
        guard let sample, sample.time > last.time else { self = past; return }
        if let lastSwitch, lastSwitch > last.time { return }
        guard past.matches(sample.limits), plan == nil || past.plan == nil || plan == past.plan else { return }
        points = past.points + points.filter { $0.time > last.time.timeIntervalSince1970 }
        plan = plan ?? past.plan
        lastSwitch = past.lastSwitch
    }
}

// Read only rate limit records. No chat text or credentials are stored.
func history() -> LimitHistory {
    let root = (ProcessInfo.processInfo.environment["CODEX_HOME"].map { URL(fileURLWithPath:$0) } ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")).appendingPathComponent("sessions")
    let cutoff = Date().addingTimeInterval(-30*86400)
    guard let files = FileManager.default.enumerator(at:root,includingPropertiesForKeys:[.contentModificationDateKey]) else { return LimitHistory() }
    let iso = ISO8601DateFormatter()
    iso.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
    var samples = [Sample]()
    var line:UnsafeMutablePointer<CChar>?
    var capacity = 0
    defer { free(line) }
    for case let file as URL in files where file.pathExtension == "jsonl" {
        guard let modified = try? file.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate,modified >= cutoff, let f = fopen(file.path,"r") else { continue }
        defer { fclose(f) }
        while true {
            let count = getline(&line,&capacity,f)
            if count < 0 { break }
            guard count < 65536, let line, strstr(line,"\"rate_limits\"") != nil,
                let event = try? JSONDecoder().decode(Event.self,from:Data(bytes:line,count:count)),
                let limits = event.payload.rate_limits,(limits.limit_id ?? "codex") == "codex",
                let date = iso.date(from:event.timestamp) ?? ISO8601DateFormatter().date(from:event.timestamp),date >= cutoff else { continue }
            samples.append(Sample(time:date,limits:limits))
        }
    }
    samples.sort { $0.time < $1.time }
    var result = LimitHistory()
    for sample in samples { result.append(sample) }
    return result
}

func forecast(_ readings:[Point], now:Double) -> String {
    prediction(readings,now:now).message
}
struct Prediction {
    let message:String
    var exhaustion:Double? = nil
}
func prediction(_ readings:[Point], now:Double) -> Prediction {
    guard let p = readings.last, p.reset > now else { return Prediction(message:"Waiting for a new cycle") }
    if p.left == 0 { return Prediction(message:"Limit reached") }
    let weekly = p.minutes >= 1440
    if now-p.time > (weekly ? 10800 : 900) { return Prediction(message:"Waiting for fresh usage") }
    let span:Double = weekly ? 86400 : 3600
    let recent = readings.reversed().prefix { $0.minutes == p.minutes && abs($0.reset-p.reset) < 120 && p.time-$0.time <= span }
    guard recent.count >= 3,let start = recent.last,p.time-start.time >= (weekly ? 7200 : 600) else { return Prediction(message:"Learning your pace…") }
    let drop = start.left-p.left
    guard drop >= 2 else { return Prediction(message:"Too little change to predict") }
    let end = p.time + Double(p.left)*(p.time-start.time)/Double(drop)
    if end >= p.reset { return Prediction(message:"On track to last until reset") }
    if end <= now { return Prediction(message:"Waiting for fresh usage") }
    let date = Date(timeIntervalSince1970:end)
    return Prediction(message:"May run out around " + (Calendar.current.isDateInToday(date) ? date.formatted(date:.omitted,time:.shortened) : date.formatted(.dateTime.weekday().hour().minute())),exhaustion:end)
}

func crossing(previous:Int, current:Int, levels:[Int]) -> Int? {
    levels.filter { previous > $0 && current <= $0 }.min()
}
let defaults = UserDefaults.standard
final class Alerts: NSObject, UNUserNotificationCenterDelegate {
    let center = UNUserNotificationCenter.current()
    override init() {
        super.init()
        center.delegate = self
    }
    func userNotificationCenter(_ center:UNUserNotificationCenter,willPresent notification:UNNotification,withCompletionHandler completionHandler:@escaping (UNNotificationPresentationOptions)->Void) {
        completionHandler(notification.request.content.sound == nil ? [.banner,.list] : [.banner,.list,.sound])
    }
    func test(sound:Bool, result:@escaping (String)->Void) {
        func report(_ message:String) {
            DispatchQueue.main.async { result(message) }
        }
        center.getNotificationSettings { settings in
            print("Notification settings", settings.authorizationStatus.rawValue, "alerts",settings.alertSetting.rawValue,"sound",settings.soundSetting.rawValue,"center",settings.notificationCenterSetting.rawValue,"style",settings.alertStyle.rawValue,"TokenBar enabled",defaults.bool(forKey:"alerts"))
            fflush(stdout)
            if settings.authorizationStatus == .denied {
                report("Allow TokenBar in System Settings → Notifications.")
                return
            }
            if settings.authorizationStatus == .notDetermined {
                report("Waiting for macOS permission…")
                self.center.requestAuthorization(options:[.alert,.sound]) { granted,error in
                    if granted { self.test(sound:sound,result:result) }
                    else { report(error?.localizedDescription ?? "Permission declined.") }
                }
                return
            }
            let content = UNMutableNotificationContent()
            content.title = "TokenBar · Test notification"
            content.body = "This is a delivery test. Your Codex allowance is unchanged."
            if sound { content.sound = .default }
            let id = "test-"+UUID().uuidString
            let request = UNNotificationRequest(identifier:id,content:content,trigger:UNTimeIntervalNotificationTrigger(timeInterval:2,repeats:false))
            self.center.add(request) { error in
                if let error { report(error.localizedDescription); return }
                report("Scheduled. Checking delivery…")
                func check(_ attempt:Int) {
                    self.center.getDeliveredNotifications { list in
                        if list.contains(where:{$0.request.identifier == id}) {
                            report("Delivered to Notification Center.")
                        } else if attempt < 6 {
                            DispatchQueue.main.asyncAfter(deadline:.now()+1) { check(attempt+1) }
                        } else { report("Sent. Delivery could not be verified.") }
                    }
                }
                DispatchQueue.main.asyncAfter(deadline:.now()+2.2) { check(0) }
            }
        }
    }
    func update(_ points:[Point], history:[Point]) {
        guard defaults.bool(forKey:"alerts") else { return }
        for minutes in [300,10080] where !points.contains(where: { $0.minutes == minutes }) {
            let key = "alert-\(minutes)"
            if defaults.bool(forKey:key+"-scheduled") {
                center.removePendingNotificationRequests(withIdentifiers:[key+"-reset"])
                defaults.removeObject(forKey:key+"-scheduled")
            }
        }
        let now = Date().timeIntervalSince1970
        let levels = (defaults.array(forKey:"levels") as? [Int]) ?? [20,10,5]
        for p in points where p.reset > now {
            let name = p.minutes == 300 ? "5-hour" : "Weekly"
            let key = "alert-\(p.minutes)"
            let resetID = key+"-reset"
            let newCycle = abs(defaults.double(forKey:key)-p.reset) > 120
            if newCycle {
                defaults.set(p.reset,forKey:key)
                defaults.set(101,forKey:key+"-min")
                for suffix in ["-scheduled","-risk","-last"] { defaults.removeObject(forKey:key+suffix) }
                center.removePendingNotificationRequests(withIdentifiers:[resetID])
            }
            if defaults.bool(forKey:"resets"), !defaults.bool(forKey:key+"-scheduled"), !quiet(p.reset) {
                let content = UNMutableNotificationContent()
                content.title = name+" reset time"
                content.body = "The scheduled reset time has arrived. Use Codex for a fresh reading."
                if defaults.bool(forKey:"sounds") { content.sound = .default }
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval:max(1,p.reset-now),repeats:false)
                center.add(UNNotificationRequest(identifier:resetID,content:content,trigger:trigger)) { error in
                    if error == nil { defaults.set(true,forKey:key+"-scheduled") }
                }
            }
            guard !quiet(now),now-p.time < 900 else { continue }
            let previous = defaults.integer(forKey:key+"-min")
            let content = UNMutableNotificationContent()
            let last = defaults.double(forKey:key+"-last")
            let cooldown = Double(defaults.integer(forKey:"cooldown"))*60
            guard now-last >= cooldown else { continue }
            let trend = history.filter { $0.minutes == p.minutes }
            let risk = prediction(trend,now:now).exhaustion
            if let level = crossing(previous:previous,current:p.left,levels:levels) {
                content.title = name+" allowance · \(p.left)% left"
                content.body = "Reached the \(level)% warning. Resets " + Date(timeIntervalSince1970:p.reset).formatted(date:.abbreviated,time:.shortened)
            } else if defaults.bool(forKey:"predict"), !defaults.bool(forKey:key+"-risk"),
                      let end = risk, p.reset-end >= (p.minutes == 300 ? 900 : 3600),p.left > 0 {
                content.title = name+" allowance may run out early"
                content.body = "At this pace you may reach zero around " + Date(timeIntervalSince1970:end).formatted(date:.abbreviated,time:.shortened) + ", before your reset."
                defaults.set(true,forKey:key+"-risk")
            } else if defaults.bool(forKey:"spikes"),p.minutes == 300,p.left > 0,
                      let drop = spike(trend), now-last >= max(3600,cooldown) {
                content.title = "Faster than usual"
                content.body = "You used \(drop) percentage points of your 5-hour limit in the past hour, at least twice your usual active hour."
            } else { continue }
            if defaults.bool(forKey:"sounds") { content.sound = .default }
            defaults.set(now,forKey:key+"-last")
            defaults.set(min(previous,p.left),forKey:key+"-min")
            center.add(UNNotificationRequest(identifier:key+"-low",content:content,trigger:nil))
        }
    }
}
func isQuiet(_ hour:Int,_ start:Int,_ end:Int) -> Bool {
    start < end ? hour >= start && hour < end : start != end && (hour >= start || hour < end)
}
func quiet(_ time:Double) -> Bool {
    defaults.bool(forKey:"quiet") && isQuiet(Calendar.current.component(.hour,from:Date(timeIntervalSince1970:time)),defaults.integer(forKey:"fromHour"),defaults.integer(forKey:"toHour"))
}
func spike(_ trend:[Point]) -> Int? {
    guard let last = trend.last else { return nil }
    var buckets = [Int:[Point]]()
    for p in trend where last.time-p.time < 7*86400 {
        buckets[Int((last.time-p.time)/3600),default:[]].append(p)
    }
    func drop(_ rows:[Point]) -> Int? {
        guard let a = rows.first,let b = rows.last, b.time-a.time >= 1800, abs(a.reset-b.reset)<120,b.left<a.left else { return nil }
        return a.left-b.left
    }
    guard let current = drop(buckets.removeValue(forKey:0) ?? []),current >= 10 else { return nil }
    let prior = buckets.values.compactMap(drop).sorted()
    guard prior.count >= 5,current >= prior[prior.count/2]*2 else { return nil }
    return current
}
