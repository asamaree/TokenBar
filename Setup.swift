import Sparkle
import SwiftUI
import ServiceManagement
import UserNotifications

final class Preferences:ObservableObject {
    @Published var automatic = (defaults.object(forKey:"SUEnableAutomaticChecks") as? Bool ?? true)
    @Published var download = defaults.bool(forKey:"SUAutomaticallyUpdate")
    @Published var delivery = ""
    @Published var page = 0
    @Published var welcome = false
    @Published var saving = false
    @Published var compact = defaults.integer(forKey:"compact")
    @Published var scroll = defaults.bool(forKey:"scroll")
    @Published var firstDay = defaults.integer(forKey:"firstDay")
    @Published var variant = defaults.integer(forKey:"variant")
    @Published var display = defaults.integer(forKey:"display")
    @Published var style = defaults.integer(forKey:"style")
    @Published var login = SMAppService.mainApp.status == .enabled
    @Published var enabled = defaults.bool(forKey:"alerts")
    @Published var levels = (defaults.array(forKey:"levels") as? [Int] ?? [20,10,5]).map(String.init).joined(separator:", ")
    @Published var predict = defaults.bool(forKey:"predict")
    @Published var spikes = defaults.bool(forKey:"spikes")
    @Published var resets = defaults.bool(forKey:"resets")
    @Published var quiet = defaults.bool(forKey:"quiet")
    @Published var from = defaults.integer(forKey:"fromHour")
    @Published var to = defaults.integer(forKey:"toHour")
    @Published var cooldown = defaults.integer(forKey:"cooldown")
    @Published var sounds = defaults.bool(forKey:"sounds")
    var parsed:[Int]? {
        if levels.trimmingCharacters(in:.whitespaces).isEmpty { return [] }
        var values = Set<Int>()
        for item in levels.components(separatedBy:",") {
            guard let n = Int(item.trimmingCharacters(in:.whitespaces)),(1...99).contains(n) else { return nil }
            values.insert(n)
        }
        return values.sorted(by:>)
    }
    var valid:Bool { !enabled || (parsed != nil && (!quiet || from != to)) }
    func save(_ monitor:Monitor) {
        guard valid,!saving else { return }
        saving = true
        if enabled {
            monitor.alerts.center.requestAuthorization(options:[.alert,.sound]) { granted,_ in
                DispatchQueue.main.async {
                    if !granted {
                        self.enabled = false
                        let alert = NSAlert()
                        alert.messageText = "Notifications are off"
                        alert.informativeText = "Allow TokenBar in System Settings → Notifications, then enable alerts in TokenBar."
                        alert.runModal()
                    }
                    self.apply(monitor)
                }
            }
        } else { apply(monitor) }
    }
    func apply(_ m:Monitor) {
        if login != (m.login.status == .enabled) {
            do {
                if login {
                    if m.login.status != .requiresApproval { try m.login.register() }
                    if m.login.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
                } else { try m.login.unregister() }
            } catch { NSAlert(error:error).runModal() }
        }
        for (key,value) in ["alerts":enabled,"resets":resets,"predict":predict,"spikes":spikes,"quiet":quiet,"sounds":sounds,"setupComplete":true] { defaults.set(value,forKey:key) }
        for (key,value) in ["fromHour":from,"toHour":to,"cooldown":cooldown,"style":style] { defaults.set(value,forKey:key) }
        if let parsed { defaults.set(parsed,forKey:"levels") }
        m.alerts.center.removeAllPendingNotificationRequests()
        for n in [300,10080] { defaults.removeObject(forKey:"alert-\(n)-scheduled") }
        defaults.set(compact,forKey:"compact")
        defaults.set(scroll,forKey:"scroll")
        defaults.set(firstDay,forKey:"firstDay")
        if variant != defaults.integer(forKey:"variant") { defaults.set(variant,forKey:"variant"); m.updateIcon() }
        let updater = m.distribution.controller.updater
        updater.automaticallyChecksForUpdates = automatic
        updater.automaticallyDownloadsUpdates = automatic && download
        m.setMode(display)
        m.alerts.update(m.sample?.points ?? [],history:m.points)
        m.settings.orderOut(nil)
        saving = false
    }
}
struct Setup: View {
    @ObservedObject var model:Preferences
    @ObservedObject var monitor:Monitor
    @Environment(\.accessibilityReduceMotion) var reduce
    var general: some View {
        let single = monitor.windows.count == 1 ? monitor.windows.first : nil
        let display = single.map { $0.window_minutes == 10080 ? 1 : 0 } ?? model.display
        return VStack(spacing:18) {
            HStack(spacing:5) {
                if model.style < 3 { Image(nsImage:statusIcon(display == 1 ? 46 : 72)) }
                if model.style != 2 {
                    let example = ["72% · 2h 18m","72%","","72%","2h 18m","72% · 2h 18m"]
                    let weekly = ["46% · 3d 5h","46%","","46%","3d 5h","46% · 3d 5h"]
                    Text(display == 2 ? example[model.style]+"  |  "+weekly[model.style] : (display == 1 ? weekly : example)[model.style])
                }
            }.font(.system(size:13)).padding(.horizontal,16).frame(height:34).background(.quaternary,in:Capsule()).help("Example usage")
            Form {
                if let single {
                    LabeledContent("Usage limit",value:single.name)
                } else {
                    Picker("Usage limit",selection:$model.display) {
                        Text("5-hour").tag(0); Text("Weekly").tag(1); Text("Both · 5-hour first").tag(2); Text("Smart · most urgent").tag(3)
                    }
                }
                Picker("Menu bar",selection:$model.style) {
                    ForEach(0..<6,id:\.self) { i in
                        Text(["Icon + percentage + time","Icon + percentage","Icon only","Percentage only","Countdown only","Percentage + time"][i]).tag(i)
                    }
                }
                if single == nil { Toggle("Scroll over TokenBar to switch limits",isOn:$model.scroll) }
                Picker("First day of week",selection:$model.firstDay) {
                    ForEach(1...7,id:\.self) { i in Text(["Sunday","Monday","Tuesday","Wednesday","Thursday","Friday","Saturday"][i-1]).tag(i) }
                }
                Toggle("Launch at login",isOn:$model.login)
            }
            Text(single != nil ? "Codex reports one limit for this account. Switching options appear when more limits are available." : "Smart prioritizes the earliest predicted shortage, then the lower remaining percentage. Scroll to cycle through 5-hour, Weekly, Both and Smart.").foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
    }
    func hour(_ binding:Binding<Int>) -> some View {
        Picker("Hour",selection:binding) {
            ForEach(0..<24,id:\.self) { h in Text(String(format:"%02d:00",h)).tag(h) }
        }.labelsHidden().frame(width:84)
    }
    var warnings: some View {
        VStack(alignment:.leading,spacing:9) {
            HStack {
                Toggle("Allow notifications",isOn:$model.enabled).toggleStyle(.switch)
                Spacer()
                Button("Send test") {
                    model.delivery = "Checking…"
                    monitor.alerts.test(sound:model.sounds) { model.delivery = $0 }
                }.disabled(model.delivery.hasSuffix("…"))
            }
            if !model.delivery.isEmpty { Text(model.delivery).font(.caption).lineLimit(2) }
            Group {
                HStack {
                    Text("Warn at % remaining")
                    TextField("20, 10, 5",text:$model.levels).frame(width:120)
                }
                Text(model.parsed == nil ? "Enter percentages from 1 to 99 separated by commas." : "Use commas between levels. Leave blank for no thresholds.").font(.caption).foregroundStyle(.secondary)
                Toggle("Warn if usage may reach zero before reset",isOn:$model.predict)
                if monitor.sample == nil || monitor.windows.contains(where: { $0.window_minutes == 300 }) {
                    Toggle("Flag unusually fast 5-hour usage",isOn:$model.spikes)
                        .help("At least 10 percentage points and twice the median of five or more prior active hours.")
                }
                Toggle("Notify at scheduled resets",isOn:$model.resets)
                Toggle("Play a sound",isOn:$model.sounds)
                HStack {
                    Toggle("Quiet hours",isOn:$model.quiet)
                    hour($model.from); Text("to"); hour($model.to)
                }
                Picker("Minimum time between usage alerts",selection:$model.cooldown) {
                    ForEach([0,5,15,30,60],id:\.self) { n in Text(n == 0 ? "None" : "\(n) min").tag(n) }
                }
                Text(model.quiet && model.from == model.to ? "Choose different start and end hours." : "Quiet hours use Mac time. The cooldown applies separately to each limit.").font(.caption).foregroundStyle(.secondary)
            }.disabled(!model.enabled)
        }
    }
    var body: some View {
        VStack(spacing:16) {
            if model.welcome {
                HStack {
                    Text("TOKENBAR").font(.caption.bold()).tracking(1.2)
                    Spacer()
                    Text("Step \(model.page+1) of 3").foregroundStyle(.secondary)
                }
                Text(["Welcome to TokenBar","Choose your menu bar","Set your warnings"][model.page]).font(.title.bold())
            } else {
                Picker("Settings",selection:$model.page) {
                    Text("General").tag(1); Text("Appearance").tag(3); Text("Notifications").tag(2); Text("About").tag(4)
                }.pickerStyle(.segmented).labelsHidden()
            }
            Group {
                if model.page == 0 {
                    VStack(spacing:17) {
                        Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:104,height:104)
                        Text("See your Codex allowance and reset countdown at a glance.").font(.title3).multilineTextAlignment(.center)
                        Label(monitor.sample == nil ? "Send a Codex prompt to get your first reading." : "Local Codex usage detected",systemImage:monitor.sample == nil ? "clock" : "checkmark.circle.fill").foregroundStyle(monitor.sample == nil ? Color.secondary : Color.green)
                        Text("TokenBar reads local Codex sessions. Your history stays on this Mac. Forecasts are estimates.").foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                } else if model.page == 1 { general } else if model.page == 2 { warnings }
                else if model.page == 3 {
                    VStack(spacing:18) {
                        Picker("Compact mode",selection:$model.compact) {
                            Text("Off").tag(0); Text("Automatic").tag(1); Text("Always").tag(2)
                        }.pickerStyle(.segmented)
                        Text("Automatic drops the countdown on narrow menu bars. Countdown-only and icon-only displays stay unchanged.").font(.callout).foregroundStyle(.secondary)
                        Divider()
                        Text("Application icon").font(.headline)
                        HStack(spacing:12) {
                            ForEach(0..<4,id:\.self) { i in
                                Button { model.variant = i } label: {
                                    VStack {
                                        if let url = Bundle.main.url(forResource:["TokenBar","Light","Dark","Mono"][i],withExtension:"icns"),let icon = NSImage(contentsOf:url) {
                                            Image(nsImage:icon).resizable().frame(width:68,height:68)
                                        }
                                        Text(["Original","Light","Dark","Mono"][i])
                                    }.padding(5).background(model.variant == i ? Color.accentColor.opacity(0.18) : Color.clear,in:RoundedRectangle(cornerRadius:12))
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                } else {
                    VStack(spacing:14) {
                        Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:90,height:90)
                        Text("TokenBar \(releaseVersion)").font(.title.bold())
                        Text("Usage estimates based on local Codex sessions. Your history stays on this Mac.")
                        Text("In Shortcuts, use Open URLs with tokenbar://usage, tokenbar://analytics or tokenbar://settings.").textSelection(.enabled)
                        HStack {
                            Button("About") { monitor.aboutApp() }
                            Button("What’s New") { monitor.distribution.showNews() }
                            Button("Check for Updates…") { monitor.updateApp() }
                        }
                        Toggle("Automatically check for updates",isOn:$model.automatic)
                        Toggle("Download and install updates when quitting",isOn:$model.download).disabled(!model.automatic)
                        Button("Uninstall TokenBar…",role:.destructive) { monitor.uninstall() }
                    }.multilineTextAlignment(.center)
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity).id(model.page).transition(.opacity)
            Divider()
            HStack {
                if model.welcome {
                    if model.page > 0 { Button("Back") { model.page -= 1 } }
                    Button("Skip setup") { defaults.set(true,forKey:"setupComplete"); monitor.settings.orderOut(nil) }.buttonStyle(.link)
                } else {
                    Button("Show welcome tour") { model.page = 0; model.welcome = true }.buttonStyle(.link)
                }
                Spacer()
                if !model.welcome { Button("Cancel") { monitor.settings.orderOut(nil) }.keyboardShortcut(.cancelAction) }
                Button(model.welcome ? (model.page == 2 ? "Finish" : "Continue") : "Save") {
                    if model.welcome && model.page < 2 { model.page += 1 } else { model.save(monitor) }
                }.keyboardShortcut(.defaultAction).disabled((!model.welcome || model.page == 2) && !model.valid)
            }
        }.padding(24).frame(width:490,height:540).animation(reduce ? nil : .easeInOut(duration:0.18),value:model.page).disabled(model.saving)
    }
}
