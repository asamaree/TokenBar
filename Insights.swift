import SwiftUI
import Charts

func countdown(_ seconds:Double) -> String {
    guard seconds > 0 else { return "—" }
    let n = Int(ceil(seconds))
    if n < 60 { return "\(n)s" }
    let m = n/60
    if m < 60 { return "\(m)m" }
    if m < 1440 { return "\(m/60)h \(m%60)m" }
    return "\(m/1440)d \(m/60%24)h"
}
func smartChoice(_ sample:Sample?,_ points:[Point],now:Double) -> Int {
    guard let sample, let w = sample.limits.secondary, w.resets_at > now else { return 0 }
    let f = sample.limits.primary
    if f.resets_at <= now { return 1 }
    func end(_ window:Window) -> Double? {
        if window.used_percent >= 100 { return now }
        let trend = points.filter { $0.minutes == window.window_minutes && abs($0.reset-window.resets_at)<120 }
        return prediction(trend,now:now).exhaustion
    }
    let a = end(f), b = end(w)
    if a != nil || b != nil { return (b ?? .infinity) < (a ?? .infinity) ? 1 : 0 }
    return w.used_percent > f.used_percent ? 1 : 0
}

struct Pace {
    var budget = "—", budgetNote = "Waiting for a weekly reading"
    var speed = "Learning", speedNote = "Needs 10 minutes of activity"
    var work = "—", workNote = "Needs 30 minutes of activity"
    init(_ points:[Point],now:Double) {
        let today = Calendar.current.startOfDay(for:Date(timeIntervalSince1970:now))
        let weekly = points.filter { $0.minutes == 10080 }
        if let w = weekly.last,w.reset > now {
            let start = weekly.first { abs($0.reset-w.reset)<120 && $0.time >= today.timeIntervalSince1970 } ?? w
            let resetDay = Calendar.current.startOfDay(for:Date(timeIntervalSince1970:w.reset-1))
            let days = max(1,(Calendar.current.dateComponents([.day],from:today,to:resetDay).day ?? 0)+1)
            let used = max(0,start.left-w.left)
            let target = Double(start.left)/Double(days)
            budget = String(format:"%.1f%% left",max(0,target-Double(used)))
            budgetNote = String(format:"%d%% used of %.1f%% today",used,target)
        }
        let usesFive = points.contains { $0.minutes == 300 }
        let active = points.filter { $0.minutes == (usesFive ? 300 : 10080) && now-$0.time < 7*86400 }
        guard let last = active.last,last.reset>now else { return }
        var secs = 0.0, spent = 0, recentSecs = 0.0, recent = 0
        for (a,b) in zip(active,active.dropFirst()) {
            let dt = b.time-a.time
            guard dt > 0,dt <= 600,abs(a.reset-b.reset)<120,a.left >= b.left else { continue }
            secs += dt; spent += a.left-b.left
            if now-b.time <= 3600 { recentSecs += dt; recent += a.left-b.left }
        }
        let avg = Double(spent)/max(1,secs)
        if secs >= 1800 && spent >= 3 {
            work = countdown(min(Double(last.left)/avg,last.reset-now))
            if last.left == 0 { work = "0m" }
            workNote = (usesFive ? "5-hour" : "Weekly")+" limit · capped at reset"
        }
        if now-last.time > 900 { speed = "Idle"; speedNote = "No fresh readings"; return }
        if recentSecs >= 600 {
            let rate = Double(recent)/recentSecs
            let ratio = rate/max(avg,0.000001)
            speed = secs < 1800 ? "Learning" : ratio < 0.7 ? "Light" : ratio < 1.4 ? "Normal" : ratio < 2 ? "Heavy" : "Very high"
            speedNote = String(format:"%.1f%% per active hour",rate*3600)
        }
    }
}

struct UsageRow {
    let time:Date
    let model:String
    let tokens:Int
}
struct UsagePayload:Decodable {
    let type:String?
    let rate_limits:Limits?
    let model:String?
    struct Info:Decodable {
        struct Count:Decodable { let total_tokens:Int }
        let total_token_usage:Count?
    }
    let info:Info?
    enum CodingKeys:String,CodingKey { case type, rate_limits, model, info }
    init(from decoder:Decoder) throws {
        let fields = try decoder.container(keyedBy:CodingKeys.self)
        type = try fields.decodeIfPresent(String.self,forKey:.type)
        model = try? fields.decode(String.self,forKey:.model)
        // A missing primary window must not discard a valid cumulative count.
        info = try? fields.decode(Info.self,forKey:.info)
        rate_limits = try? fields.decode(Limits.self,forKey:.rate_limits)
    }
}
final class UsageStore:ObservableObject {
    @Published var hovered:Date?
    @Published var range = 7
    @Published var selected:String?
    var start:Date {
        var c = Calendar.current
        c.firstWeekday = defaults.integer(forKey:"firstDay")
        if range == 0 { return c.dateInterval(of:.weekOfYear,for:Date())!.start }
        return c.date(byAdding:.day,value:1-range,to:c.startOfDay(for:Date()))!
    }
    func export(_ filtered:[UsageRow]) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "TokenBar-usage.csv"
        guard panel.runModal() == .OK,let url = panel.url else { return }
        let iso = ISO8601DateFormatter()
        var csv = "timestamp_utc,model,tokens\n"
        for row in filtered {
            let model = row.model.filter { $0.isLetter || $0.isNumber || "-._/".contains($0) }
            csv += "\(iso.string(from:row.time)),\"\(model.first == "-" ? "'" : "")\(model)\",\(row.tokens)\n"
        }
        do { try csv.write(to:url,atomically:true,encoding:.utf8) } catch { NSAlert(error:error).runModal() }
    }
}

struct Insights:View {
    @ObservedObject var monitor:Monitor
    @ObservedObject var store:UsageStore
    func card(_ label:String,_ value:String,_ note:String) -> some View {
        VStack(alignment:.leading,spacing:6) {
            Text(label).font(.headline).foregroundStyle(.secondary)
            Text(value).font(.system(size:23,weight:.semibold,design:.rounded))
            Text(note).font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth:.infinity,alignment:.leading).padding(14).background(.quaternary,in:RoundedRectangle(cornerRadius:14))
    }
    var body: some View {
        let profile = monitor.snapshot.profiles[store.selected ?? monitor.snapshot.active] ?? Profile()
        let pace = Pace(profile.history.points,now:Date().timeIntervalSince1970)
        let boundary = store.start
        let rows = profile.rows.filter { $0.time >= boundary }
        let hours = store.range == 1
        let cal = Calendar.current
        let grouped = Dictionary(grouping:rows) { cal.dateInterval(of:hours ? .hour : .day,for:$0.time)!.start }
        let models = Dictionary(grouping:rows,by:{$0.model}).mapValues { $0.reduce(0){$0+$1.tokens} }
        let total = rows.reduce(0){$0+$1.tokens}
        let priorStart = boundary.addingTimeInterval(-Date().timeIntervalSince(boundary))
        let prior = profile.rows.filter { $0.time >= priorStart && $0.time < boundary }.reduce(0){$0+$1.tokens}
        return VStack(alignment:.leading,spacing:16) {
            HStack {
                Text("Usage overview").font(.title.bold())
                Spacer()
                if monitor.busy { ProgressView().controlSize(.small) }
                Picker("History",selection:$store.selected) {
                    Text("Current · " + monitor.snapshot.current.title).tag(String?.none)
                    ForEach(monitor.snapshot.keys,id:\.self) { key in
                        Text(monitor.snapshot.profiles[key]?.title ?? "Session").tag(Optional(key))
                    }
                }.labelsHidden().frame(width:210).help("Session histories have no reliable account identifier.")
                Button { monitor.refresh() } label: { Image(systemName:"arrow.clockwise") }.help("Reload local history")
                Button("Export CSV") { store.export(rows) }.disabled(rows.isEmpty)
            }
            HStack {
                card("Daily budget",pace.budget,pace.budgetNote)
                card("Active time left",pace.work,pace.workNote)
                card("Usage speed",pace.speed,pace.speedNote)
            }
            Text("Daily budget divides the first observed weekly balance today across remaining calendar days. Active time estimates use the past 7 days of readings, excluding gaps over 10 minutes. Speed compares the last hour with that baseline.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            Divider()
            HStack {
                VStack(alignment:.leading) {
                    if let hovered = store.hovered {
                        let events = grouped[hovered] ?? []
                        Text("\(events.reduce(0){$0+$1.tokens}.formatted()) tokens").font(.title2.bold())
                        Text(hovered.formatted(date:.abbreviated,time:hours ? .shortened : .omitted)+" · \(events.count) readings").font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text("\(total.formatted()) tokens").font(.title2.bold())
                        Text(prior == 0 ? "No previous period recorded" : String(format:"%+.1f%% vs. previous equal period",100*(Double(total)/Double(prior)-1))).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Picker("Period",selection:$store.range) {
                    Text("Today").tag(1); Text("This week").tag(0); Text("7 days").tag(7); Text("30 days").tag(30)
                }.labelsHidden().pickerStyle(.segmented).frame(width:330)
            }
            tokenChart(grouped,boundary:boundary,hours:hours)
                .onChange(of:store.range) { store.hovered = nil }
                .onChange(of:store.selected) { store.hovered = nil }
            breakdown(models,rows:rows)
            let empty = Set(profile.history.points.filter { $0.time >= boundary.timeIntervalSince1970 && $0.left == 0 }.map { Int($0.reset/120) })
            Text("\(empty.count) exhausted cycles observed  ·  Counts include cached input and differ from allowance usage.").font(.caption).foregroundStyle(.secondary)
        }.padding(24).frame(width:780,height:658)
    }
    @ViewBuilder func tokenChart(_ grouped:[Date:[UsageRow]],boundary:Date,hours:Bool) -> some View {
        if grouped.isEmpty {
            Label(monitor.busy ? "Reading local history…" : "No recorded tokens for this period",systemImage:"chart.bar")
                .foregroundStyle(.secondary).frame(height:142)
        } else {
            let end = Calendar.current.dateInterval(of:hours ? .hour : .day,for:Date())!.end
            Chart(grouped.keys.sorted(),id:\.self) { date in
                BarMark(x:.value("Time",date,unit:hours ? .hour : .day),y:.value("Tokens",grouped[date]!.reduce(0){$0+$1.tokens})).cornerRadius(4).foregroundStyle(.blue.gradient)
                    .opacity(store.hovered == nil || store.hovered == date ? 1 : 0.38)
            }.chartXScale(domain:boundary...end)
            .chartOverlay { proxy in
                GeometryReader { geo in
                    Rectangle().fill(.clear).contentShape(Rectangle()).onContinuousHover { phase in
                        guard case let .active(location) = phase, let frame = proxy.plotFrame,
                              geo[frame].contains(location),
                              let date:Date = proxy.value(atX:location.x-geo[frame].minX)
                        else { store.hovered = nil; return }
                        let bucket = Calendar.current.dateInterval(of:hours ? .hour : .day,for:date)?.start
                        if store.hovered != bucket { store.hovered = bucket }
                    }
                }
            }
            .chartYAxis { AxisMarks { value in
                AxisGridLine()
                AxisValueLabel { if let n = value.as(Int.self) { Text(n.formatted(.number.notation(.compactName))) } }
            }}.frame(height:142)
        }
    }
    func breakdown(_ models:[String:Int],rows:[UsageRow]) -> some View {
            HStack(alignment:.top,spacing:24) {
                VStack(alignment:.leading,spacing:8) {
                    Text("By model").font(.headline)
                    ScrollView {
                        ForEach(models.keys.sorted { models[$0]! > models[$1]! },id:\.self) { key in
                            HStack { Text(key); Spacer(); Text(models[key]!.formatted()).monospacedDigit() }
                        }
                    }
                }
                VStack(alignment:.leading,spacing:8) {
                    Text("Activity by hour").font(.headline)
                    ActivityGrid(rows:rows)
                }
            }.frame(height:134)
    }
}
struct ActivityGrid:View {
    let rows:[UsageRow]
    var body:some View {
        let c = Calendar.current
        let days = ["Sun","Mon","Tue","Wed","Thu","Fri","Sat"]
        let values = Dictionary(grouping:rows) { (c.component(.weekday,from:$0.time)-1)*24+c.component(.hour,from:$0.time) }.mapValues { $0.reduce(0){$0+$1.tokens} }
        let peak = max(1,values.values.max() ?? 1)
        return VStack(spacing:2) {
            ForEach(0..<7,id:\.self) { i in
                let d = (i+max(1,defaults.integer(forKey:"firstDay"))-1)%7
                HStack(spacing:3) {
                    Text(days[d]).font(.system(size:10)).frame(width:26,alignment:.leading)
                    ForEach(0..<24,id:\.self) { h in
                        let n = values[d*24+h] ?? 0
                        RoundedRectangle(cornerRadius:2).fill(n == 0 ? Color.secondary.opacity(0.10) : Color.teal.opacity(0.25+0.75*sqrt(Double(n)/Double(peak)))).frame(width:10,height:10).help("\(days[d]) \(h):00 · \(n.formatted()) tokens")
                    }
                }
            }
            HStack { Text("00"); Spacer(); Text("06"); Spacer(); Text("12"); Spacer(); Text("18"); Spacer(); Text("23") }.font(.caption2).padding(.leading,28)
        }.fixedSize()
    }
}
