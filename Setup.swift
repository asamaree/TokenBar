import Sparkle
import SwiftUI
import ServiceManagement
import UserNotifications

final class Preferences:ObservableObject {
    @Published var appearance = defaults.integer(forKey:"appearance")
    @Published var reportBug = true
    @Published var subject = ""
    @Published var details = ""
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
        defaults.set(appearance,forKey:"appearance")
        m.applyAppearance()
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
        return VStack(spacing:18) {
            preview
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
                Toggle("Flag unusually fast usage",isOn:$model.spikes)
                    .help("At least 10 percentage points and twice the median of five or more prior active hours.")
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
    private var pages: [(Int,String,String)] {
        [(1,"General","gearshape"),(3,"Appearance","paintbrush"),(2,"Notifications","bell"),
         (5,"Diagnostics","stethoscope"),(6,"Feedback","bubble.left.and.bubble.right"),(4,"About","info.circle")]
    }
    private var preview: some View {
        let options = monitor.windows
        let live = !options.isEmpty
        let index = model.display == 3 ? smartChoice(monitor.sample,monitor.points,now:Date().timeIntervalSince1970) : model.display
        let selected = options.count > 1 && index == 1 ? options.last : options.first
        let compact = model.compact == 2
        let both = model.display == 2 && options.count > 1
        let prefix = model.display == 3 && options.count > 1 ? (index == 1 ? "W " : "5h ") : ""
        func title(_ window:Window?) -> String {
            if model.style == 4 { return window.map { countdown($0.resets_at-Date().timeIntervalSince1970) } ?? "2h 18m" }
            if compact || [1,3].contains(model.style) { return window?.remaining ?? "72%" }
            return window?.barText ?? "72% · 2h 18m"
        }
        return VStack(spacing:7) {
            HStack(spacing:5) {
                if model.style < 3 { Image(nsImage:statusIcon(live ? selected?.percent : 72)) }
                if model.style != 2 {
                    Text(both ? options.map { title($0) }.joined(separator:"  |  ") : prefix + title(selected))
                        .monospacedDigit()
                }
            }.font(.system(size:13)).padding(.horizontal,16).frame(height:34).background(.quaternary,in:Capsule())
            Text(live ? "Menu bar preview · " + monitor.snapshot.current.title : "Menu bar preview · Example")
                .font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth:.infinity)
    }
    var body: some View {
        HStack(spacing:0) {
            if !model.welcome {
                List {
                    ForEach(pages,id:\.0) { item in
                        Button {
                            model.page = item.0
                        } label: {
                            HStack(spacing:9) {
                                Image(systemName:item.2).frame(width:18).foregroundStyle(Color.accentColor)
                                Text(item.1).fontWeight(model.page == item.0 ? .medium : .regular)
                                Spacer()
                            }.foregroundStyle(.primary).padding(.horizontal,9).frame(height:32)
                                .background(model.page == item.0 ? Color.accentColor.opacity(0.18) : Color.clear,in:RoundedRectangle(cornerRadius:8))
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityAddTraits(model.page == item.0 ? .isSelected : [])
                    }
                }.listStyle(.sidebar).frame(width:176).accessibilityLabel("Settings sections")
                Divider()
            }
            VStack(spacing:16) {
                if model.welcome {
                    HStack {
                        Text("TOKENBAR").font(.caption.bold()).tracking(1.2)
                        Spacer()
                        Text("Step \(model.page+1) of 3").foregroundStyle(.secondary)
                    }
                    Text(["Welcome to TokenBar","Choose your menu bar","Set your warnings"][model.page]).font(.title.bold())
                } else {
                    Text(pages.first { $0.0 == model.page }?.1 ?? "Settings")
                        .font(.title2.bold()).frame(maxWidth:.infinity,alignment:.leading)
                }
                ScrollView {
                    content.frame(maxWidth:.infinity,alignment:.leading).padding(3)
                }.scrollBounceBehavior(.basedOnSize)
                Divider()
                actions
            }.padding(24).frame(maxWidth:.infinity)
        }.frame(width:710,height:546)
        .preferredColorScheme(model.appearance == 0 ? nil : model.appearance == 1 ? .light : .dark)
        .animation(reduce ? nil : .easeInOut(duration:0.18),value:model.page).disabled(model.saving)
    }
    private var content:some View {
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
                        Picker("Theme",selection:$model.appearance) {
                            Text("System").tag(0); Text("Light").tag(1); Text("Dark").tag(2)
                        }.pickerStyle(.segmented)
                        preview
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
                } else if model.page == 5 { diagnostics }
                else if model.page == 6 { feedback }
                else {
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
            }.id(model.page).transition(.opacity)
    }
    private var actions:some View {
            HStack {
                if model.welcome {
                    if model.page > 0 { Button("Back") { model.page -= 1 } }
                    Button("Skip setup") { defaults.set(true,forKey:"setupComplete"); monitor.settings.orderOut(nil) }.buttonStyle(.link)
                } else {
                    Button("Show welcome tour") { model.page = 0; model.welcome = true }.buttonStyle(.link)
                }
                Spacer()
                if !model.welcome { Button("Cancel") { monitor.settings.orderOut(nil) }.keyboardShortcut(.cancelAction) }
                Button(model.welcome ? (model.page == 2 ? "Finish" : "Continue") : "Save Settings") {
                    if model.welcome && model.page < 2 { model.page += 1 } else { model.save(monitor) }
                }.keyboardShortcut(.defaultAction).disabled((!model.welcome || model.page == 2) && !model.valid)
            }
    }
    private var diagnostics:some View {
        let data = monitor.snapshot
        return VStack(alignment:.leading,spacing:15) {
            Label(data.status,systemImage:data.error != nil ? "exclamationmark.triangle" : "waveform.path.ecg").font(.headline)
            GroupBox {
                VStack(spacing:10) {
                    LabeledContent("History",value:data.current.title.isEmpty ? "Waiting for data" : data.current.title)
                    LabeledContent("Last reading",value:monitor.sample?.time.formatted(date:.abbreviated,time:.shortened) ?? "None")
                    LabeledContent("Last check",value:data.checked?.formatted(date:.omitted,time:.standard) ?? "Pending")
                    LabeledContent("Monitoring",value:monitor.watching ? "File events + periodic checks" : "Periodic checks")
                    LabeledContent("History cache",value:data.persistent ? "SQLite" : "In memory")
                    LabeledContent("Session files",value:String(data.files))
                    LabeledContent("Skipped records",value:String(data.skipped))
                    LabeledContent("Last scan",value:ByteCountFormatter.string(fromByteCount:data.bytesRead,countStyle:.file))
                }.padding(8)
            }
            Text("TokenBar reads local Codex sessions. Unidentified readings stay in separate session histories. Rebuilding the cache leaves your original sessions intact.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            HStack {
                Button("Check Now") { monitor.manualRefresh() }.keyboardShortcut("r")
                Button("Rebuild Cache") { monitor.rebuildCache() }
                if monitor.busy { ProgressView().controlSize(.small) }
                Spacer()
                Button("Report a Bug…") { model.reportBug = true; model.page = 6 }
            }.disabled(monitor.busy)
        }
    }
    private var feedback:some View {
        VStack(alignment:.leading,spacing:13) {
            Picker("Type",selection:$model.reportBug) {
                Text("Report a bug").tag(true)
                Text("Suggest an improvement").tag(false)
            }.pickerStyle(.segmented).labelsHidden()
            TextField("Short title",text:$model.subject).textFieldStyle(.roundedBorder)
            Text(model.reportBug ? "What happened? Include the steps to reproduce it and what you expected." : "What would you like TokenBar to do?")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            TextEditor(text:$model.details).font(.body).frame(height:108).padding(6)
                .background(Color(nsColor:.textBackgroundColor),in:RoundedRectangle(cornerRadius:8))
                .overlay(RoundedRectangle(cornerRadius:8).stroke(.separator))
                .accessibilityLabel("Feedback details")
            Text("Your title, details and TokenBar version will open in a GitHub draft in your browser. Submitted issues are public. Leave out personal data, logs and keys.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            HStack {
                Link("View existing issues",destination:projectURL.appendingPathComponent("issues"))
                Spacer()
                Button("Review on GitHub…") {
                    if let url = model.issueURL { NSWorkspace.shared.open(url) }
                }.disabled(model.issueURL == nil)
            }
            if model.subject.count > 100 || model.details.count > 1000 {
                Text("Use up to 100 characters for the title and 1,000 for details.").foregroundStyle(.orange)
            }
        }
    }
}
extension Preferences {
    var issueURL:URL? {
        let title = subject.trimmingCharacters(in:.whitespacesAndNewlines)
        let body = details.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !title.isEmpty,!body.isEmpty,subject.count <= 100,details.count <= 1000 else { return nil }
        var url = URLComponents(url:projectURL.appendingPathComponent("issues/new"),resolvingAgainstBaseURL:false)!
        url.queryItems = [URLQueryItem(name:"title",value:(reportBug ? "[Bug] " : "[Feedback] ")+title),
                          URLQueryItem(name:"body",value:body+"\n\nTokenBar "+releaseVersion)]
        url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of:"+",with:"%2B")
        return url.url
    }
}
