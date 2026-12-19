import Sparkle
import SwiftUI
import ServiceManagement
import UserNotifications

final class Preferences:ObservableObject {
    weak var monitor:Monitor?
    var updateTitle:(()->Void)?
    @Published var search = ""
    @Published var appearance = defaults.integer(forKey:"appearance") {
        didSet {
            guard let monitor, oldValue != appearance else { return }
            defaults.set(appearance,forKey:"appearance")
            monitor.applyAppearance()
        }
    }
    private var previousPages = [Int]()
    private var nextPages = [Int]()
    var canGoBack:Bool { !previousPages.isEmpty }
    var canGoForward:Bool { !nextPages.isEmpty }
    func navigate(_ destination:Int) {
        guard destination != page else { return }
        previousPages.append(page)
        nextPages.removeAll()
        page = destination
    }
    func move(back:Bool) {
        if back, let destination = previousPages.popLast() {
            nextPages.append(page)
            page = destination
        } else if !back, let destination = nextPages.popLast() {
            previousPages.append(page)
            page = destination
        }
        search = ""
    }
    @Published var reportBug = true
    @Published var subject = ""
    @Published var details = ""
    @Published var automatic = (defaults.object(forKey:"SUEnableAutomaticChecks") as? Bool ?? true) {
        didSet {
            guard let monitor, oldValue != automatic else { return }
            if !automatic { download = false }
            monitor.distribution.controller.updater.automaticallyChecksForUpdates = automatic
        }
    }
    @Published var download = defaults.bool(forKey:"SUAutomaticallyUpdate") {
        didSet {
            guard let monitor, oldValue != download else { return }
            monitor.distribution.controller.updater.automaticallyDownloadsUpdates = automatic && download
        }
    }
    @Published var delivery = ""
    @Published var page = 0 { didSet { updateTitle?() } }
    @Published var welcome = false
    @Published var compact = defaults.integer(forKey:"compact") {
        didSet { updateMenu("compact",compact) }
    }
    @Published var scroll = defaults.bool(forKey:"scroll") {
        didSet { updateMenu("scroll",scroll) }
    }
    @Published var firstDay = defaults.integer(forKey:"firstDay") {
        didSet {
            guard let monitor, oldValue != firstDay else { return }
            defaults.set(firstDay,forKey:"firstDay")
            monitor.usage.objectWillChange.send()
        }
    }
    @Published var variant = defaults.integer(forKey:"variant") {
        didSet {
            guard let monitor, oldValue != variant else { return }
            defaults.set(variant,forKey:"variant")
            monitor.updateIcon()
        }
    }
    @Published var style = defaults.integer(forKey:"style") {
        didSet { updateMenu("style",style) }
    }
    @Published var login = SMAppService.mainApp.status == .enabled
    @Published var levels = (defaults.array(forKey:"levels") as? [Int] ?? [20,10,5]).map(String.init).joined(separator:", ") {
        didSet {
            if monitor != nil, let parsed { defaults.set(parsed,forKey:"levels") }
        }
    }
    @Published var predict = defaults.bool(forKey:"predict") {
        didSet { if monitor != nil { defaults.set(predict,forKey:"predict") } }
    }
    @Published var spikes = defaults.bool(forKey:"spikes") {
        didSet { if monitor != nil { defaults.set(spikes,forKey:"spikes") } }
    }
    @Published var resets = defaults.bool(forKey:"resets") {
        didSet { updateReminders("resets",resets) }
    }
    @Published var quiet = defaults.bool(forKey:"quiet") {
        didSet { updateQuietHours() }
    }
    @Published var from = defaults.integer(forKey:"fromHour") {
        didSet { updateQuietHours() }
    }
    @Published var to = defaults.integer(forKey:"toHour") {
        didSet { updateQuietHours() }
    }
    @Published var cooldown = defaults.integer(forKey:"cooldown") {
        didSet { if monitor != nil { defaults.set(cooldown,forKey:"cooldown") } }
    }
    @Published var sounds = defaults.bool(forKey:"sounds") {
        didSet { updateReminders("sounds",sounds) }
    }
    var parsed:[Int]? {
        if levels.trimmingCharacters(in:.whitespaces).isEmpty { return [] }
        var values = Set<Int>()
        for item in levels.components(separatedBy:",") {
            guard let n = Int(item.trimmingCharacters(in:.whitespaces)),(1...99).contains(n) else { return nil }
            values.insert(n)
        }
        return values.sorted(by:>)
    }
    private func updateMenu(_ key:String,_ value:Any) {
        guard let monitor else { return }
        defaults.set(value,forKey:key)
        monitor.render()
    }

    private func updateReminders(_ key:String,_ value:Bool) {
        guard let monitor else { return }
        defaults.set(value,forKey:key)
        if monitor.alertsEnabled { monitor.refreshReminders() }
    }

    private func updateQuietHours() {
        guard monitor != nil else { return }
        if from == to {
            if !quiet { updateReminders("quiet",false) }
            return
        }
        defaults.set(from,forKey:"fromHour")
        defaults.set(to,forKey:"toHour")
        updateReminders("quiet",quiet)
    }

    func setLogin(_ requested:Bool) {
        guard let monitor else { return }
        do {
            if requested {
                if monitor.login.status != .requiresApproval { try monitor.login.register() }
                if monitor.login.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            } else { try monitor.login.unregister() }
        } catch { NSAlert(error:error).runModal() }
        login = monitor.login.status == .enabled
    }
}

extension Monitor {
    func setNotifications(_ requested:Bool) {
        guard !requestingAlerts else { return }
        guard requested else {
            alertsEnabled = false
            defaults.set(false,forKey:"alerts")
            refreshReminders()
            return
        }
        requestingAlerts = true
        alerts.center.requestAuthorization(options:[.alert,.sound]) { granted,error in
            DispatchQueue.main.async {
                self.requestingAlerts = false
                self.alertsEnabled = granted
                defaults.set(granted,forKey:"alerts")
                if granted {
                    self.refreshReminders()
                } else {
                    let alert = NSAlert()
                    alert.messageText = "Notifications are off"
                    alert.informativeText = error?.localizedDescription ?? "Allow TokenBar in System Settings → Notifications, then enable alerts in TokenBar."
                    alert.runModal()
                }
            }
        }
    }
    func refreshReminders() {
        let keys = ["alert-300","alert-10080"]
        alerts.center.removePendingNotificationRequests(withIdentifiers:keys.map { $0+"-reset" })
        for key in keys { defaults.removeObject(forKey:key+"-scheduled") }
        alerts.update(sample?.points ?? [],history:points,remindersOnly:true)
    }
}

struct SettingsPage:Identifiable {
    let id:Int
    let name:String
    let icon:String
    let color:Color
    let keywords:String
    static let all = [
        SettingsPage(id:1,name:"General",icon:"gearshape.fill",color:.gray,keywords:"login launch startup menu bar usage smart scroll week countdown"),
        SettingsPage(id:3,name:"Appearance",icon:"circle.lefthalf.filled",color:.black,keywords:"theme system light dark compact icon preview"),
        SettingsPage(id:2,name:"Notifications",icon:"bell.fill",color:.red,keywords:"warning quiet hours usage level alerts reset sound spike threshold"),
        SettingsPage(id:5,name:"Diagnostics",icon:"waveform.path.ecg",color:.green,keywords:"history sessions cache rebuild status monitoring reading refresh"),
        SettingsPage(id:6,name:"Feedback",icon:"bubble.left.and.bubble.right.fill",color:.purple,keywords:"report bug problem suggestion issue github"),
        SettingsPage(id:4,name:"About",icon:"info.circle.fill",color:.blue,keywords:"version updates uninstall shortcuts welcome tour release")
    ]
    static func matching(_ text:String) -> [SettingsPage] {
        let query = text.trimmingCharacters(in:.whitespacesAndNewlines)
        return all.filter { query.isEmpty || ($0.name+" "+$0.keywords).localizedCaseInsensitiveContains(query) }
    }
}

final class SettingsController:NSSplitViewController,NSToolbarDelegate {
    let model:Preferences
    private let navigation = NSToolbarItemGroup(itemIdentifier:.init("SettingsHistory"))
    init(model:Preferences, monitor:Monitor) {
        self.model = model
        super.init(nibName:nil,bundle:nil)
        splitView.isVertical = true
        splitView.dividerStyle = .thin
        let sidebar = NSHostingController(rootView:SettingsSidebar(model:model,monitor:monitor))
        let detail = NSHostingController(rootView:Setup(model:model,monitor:monitor))
        sidebar.sizingOptions = []
        detail.sizingOptions = []
        let item = NSSplitViewItem(sidebarWithViewController:sidebar)
        item.minimumThickness = 211
        item.maximumThickness = 270
        item.preferredThicknessFraction = 232.0/740
        item.canCollapse = false
        item.canCollapseFromWindowResize = false
        item.titlebarSeparatorStyle = .none
        addSplitViewItem(item)
        let content = NSSplitViewItem(viewController:detail)
        content.titlebarSeparatorStyle = .none
        content.minimumThickness = 476
        addSplitViewItem(content)
    }
    required init?(coder:NSCoder) { fatalError("Settings is created programmatically") }
    func attach(to window:NSWindow) {
        navigation.label = "Navigation"
        navigation.isNavigational = true
        navigation.selectionMode = .momentary
        navigation.controlRepresentation = .expanded
        navigation.autovalidates = false
        navigation.subitems = ["Back","Forward"].enumerated().map { index,name in
            let item = NSToolbarItem(itemIdentifier:.init(name))
            item.label = name
            item.toolTip = name
            item.image = NSImage(systemSymbolName:index == 0 ? "chevron.backward" : "chevron.forward",accessibilityDescription:name)
            item.target = self
            item.action = index == 0 ? #selector(goBack) : #selector(goForward)
            item.autovalidates = false
            return item
        }
        let toolbar = NSToolbar(identifier:"TokenBarSettings")
        toolbar.displayMode = .iconOnly
        toolbar.delegate = self
        window.toolbar = toolbar
        model.updateTitle = { [weak self,weak window] in
            guard let self,let window else { return }
            window.title = SettingsPage.all.first { $0.id == self.model.page }?.name ?? "TokenBar"
            self.navigation.subitems[0].isEnabled = self.model.canGoBack
            self.navigation.subitems[1].isEnabled = self.model.canGoForward
        }
        model.updateTitle?()
    }
    @objc func goBack() { model.move(back:true) }
    @objc func goForward() { model.move(back:false) }
    func toolbarDefaultItemIdentifiers(_ toolbar:NSToolbar) -> [NSToolbarItem.Identifier] {
        [.sidebarTrackingSeparator,navigation.itemIdentifier,.flexibleSpace]
    }
    func toolbarAllowedItemIdentifiers(_ toolbar:NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }
    func toolbar(_ toolbar:NSToolbar,itemForItemIdentifier id:NSToolbarItem.Identifier,willBeInsertedIntoToolbar flag:Bool) -> NSToolbarItem? {
        id == navigation.itemIdentifier ? navigation : nil
    }
}

private struct SettingsSearch:NSViewRepresentable {
    @Binding var text:String
    let submit:()->Void
    final class Coordinator:NSObject,NSSearchFieldDelegate {
        var parent:SettingsSearch
        init(_ parent:SettingsSearch) { self.parent = parent }
        func controlTextDidChange(_ notification:Notification) {
            if let field = notification.object as? NSSearchField { parent.text = field.stringValue }
        }
        @objc func search(_ sender:NSSearchField) {
            parent.text = sender.stringValue
            if !sender.stringValue.isEmpty { parent.submit() }
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context:Context) -> NSSearchField {
        let field = NSSearchField()
        field.placeholderString = "Search"
        field.controlSize = .large
        field.delegate = context.coordinator
        field.target = context.coordinator
        field.action = #selector(Coordinator.search(_:))
        field.sendsWholeSearchString = true
        field.setAccessibilityLabel("Search settings")
        return field
    }
    func updateNSView(_ field:NSSearchField,context:Context) {
        context.coordinator.parent = self
        if field.stringValue != text { field.stringValue = text }
    }
}

struct SettingsSidebar:View {
    @ObservedObject var model:Preferences
    @ObservedObject var monitor:Monitor
    @Environment(\.colorScheme) private var scheme
    private var ink:Color { scheme == .dark ? .white.opacity(0.94) : .black.opacity(0.90) }
    var body:some View {
        let matches = SettingsPage.matching(model.search)
        VStack(spacing:0) {
            SettingsSearch(text:$model.search) {
                if let first = matches.first { model.navigate(first.id) }
            }.frame(height:29).padding(.horizontal,10).padding(.top,8)
            if model.search.isEmpty {
                HStack(spacing:8) {
                    Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:44,height:44)
                    VStack(alignment:.leading,spacing:3) {
                        Text("TokenBar").font(.headline).foregroundStyle(ink)
                        Text(monitor.snapshot.current.title.isEmpty ? "Codex usage" : monitor.snapshot.current.title)
                            .font(.callout).foregroundStyle(ink.opacity(0.6)).lineLimit(1)
                    }
                    Spacer()
                }.padding(.horizontal,13).padding(.vertical,13)
            }
            if matches.isEmpty {
                Text("No matching settings").foregroundStyle(.secondary).padding(.top,22)
                Spacer()
            } else {
                List {
                    ForEach(matches) { page in
                        let selected = model.page == page.id
                        Button {
                            model.navigate(page.id)
                        } label:{
                            HStack(spacing:8) {
                                Image(systemName:page.icon).font(.system(size:13,weight:.medium))
                                    .foregroundStyle(.white).frame(width:20,height:20)
                                    .background(page.color.gradient,in:RoundedRectangle(cornerRadius:5,style:.continuous))
                                    .shadow(color:.black.opacity(0.13),radius:1,y:1)
                                Text(page.name).fontWeight(selected ? .semibold : .regular)
                                    .foregroundStyle(selected ? .white : ink)
                                Spacer()
                            }.padding(.horizontal,9).frame(height:32)
                                .background(selected ? Color.accentColor : .clear,in:RoundedRectangle(cornerRadius:8,style:.continuous))
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
                            .listRowInsets(EdgeInsets(top:0,leading:0,bottom:0,trailing:0))
                    }
                }.listStyle(.sidebar).scrollContentBackground(.hidden).padding(.horizontal,-6).accessibilityLabel("Settings sections")
                    .onMoveCommand { direction in
                        guard direction == .up || direction == .down else { return }
                        let index = matches.firstIndex(where:{ $0.id == model.page }) ?? -1
                        model.navigate(matches[max(0,min(matches.count-1,index+(direction == .up ? -1 : 1)))].id)
                    }
            }
        }
    }
}

struct Setup: View {
    @ObservedObject var model:Preferences
    @ObservedObject var monitor:Monitor
    private var preview: some View {
        let options = monitor.windows
        let live = !options.isEmpty
        let index = monitor.mode == 3 ? smartChoice(monitor.sample,monitor.points,now:Date().timeIntervalSince1970) : monitor.mode
        let selected = options.count > 1 && index == 1 ? options.last : options.first
        let compact = model.compact == 2
        let both = monitor.mode == 2 && options.count > 1
        let prefix = monitor.mode == 3 && options.count > 1 ? (index == 1 ? "W " : "5h ") : ""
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
    var body:some View {
        VStack(spacing:0) {
            if model.welcome {
                VStack(spacing:8) {
                    Text("Step \(model.page + 1) of 3").font(.callout).foregroundStyle(.secondary)
                    Text(["Welcome to TokenBar","Choose your menu bar","Set your warnings"][model.page]).font(.title.bold())
                }.padding(.top,18)
            }
            if model.welcome && model.page == 0 {
                Spacer()
                VStack(spacing:17) {
                    Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:104,height:104)
                    Text("See your Codex allowance and reset countdown at a glance.").font(.title3)
                    Label(monitor.sample == nil ? "Send a Codex prompt to get your first reading." : "Local Codex usage detected",systemImage:monitor.sample == nil ? "clock" : "checkmark.circle.fill")
                        .foregroundStyle(monitor.sample == nil ? Color.secondary : Color.green)
                    Text("TokenBar reads local Codex sessions. Your history stays on this Mac. Forecasts are estimates.").foregroundStyle(.secondary)
                }.multilineTextAlignment(.center).frame(maxWidth:430)
                Spacer()
            } else {
                Form {
                    switch model.page {
                    case 1: general
                    case 2: warnings
                    case 3: appearance
                    case 5: diagnostics
                    case 6: feedback
                    default: about
                    }
                }.formStyle(.grouped).toggleStyle(.switch).id(model.page)
            }
            if model.welcome {
                Divider()
                tourActions.padding(.horizontal,20).padding(.vertical,13)
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
    }

    private func finishTour() {
        defaults.set(true,forKey:"setupComplete")
        monitor.settings.close()
    }

    private var tourActions:some View {
        HStack {
            if model.page > 0 { Button("Back") { model.page -= 1 } }
            Button("Skip Setup",action:finishTour).buttonStyle(.link)
            Spacer()
            Button(model.page == 2 ? "Finish" : "Continue") {
                if model.page < 2 { model.page += 1 } else { finishTour() }
            }.keyboardShortcut(.defaultAction)
                .disabled(model.page == 2 && monitor.alertsEnabled && (model.parsed == nil || (model.quiet && model.from == model.to)))
        }
    }

    @ViewBuilder private var general:some View {
        Section { preview.padding(.vertical,5) }
        Section {
            if monitor.windows.count == 1, let single = monitor.windows.first {
                LabeledContent("Usage Limit",value:single.name)
            } else {
                Picker("Usage Limit",selection:Binding(get:{ monitor.mode },set:monitor.setMode)) {
                    Text("5-hour").tag(0); Text("Weekly").tag(1); Text("Both · 5-hour first").tag(2); Text("Smart · most urgent").tag(3)
                }
            }
            Picker("Menu Bar",selection:$model.style) {
                ForEach(0..<6,id:\.self) { i in
                    Text(["Icon + percentage + time","Icon + percentage","Icon only","Percentage only","Countdown only","Percentage + time"][i]).tag(i)
                }
            }
            if monitor.windows.count != 1 { Toggle("Scroll to switch limits",isOn:$model.scroll) }
        } footer:{
            Text(monitor.windows.count == 1 ? "Codex reports one limit for this account. Switching options appear when more limits are available." : "Smart shows the limit expected to run out first. If neither is at risk, it shows the lower remaining percentage.")
        }
        Section {
            Picker("First Day of Week",selection:$model.firstDay) {
                ForEach(1...7,id:\.self) { i in Text(["Sunday","Monday","Tuesday","Wednesday","Thursday","Friday","Saturday"][i-1]).tag(i) }
            }
            Toggle("Launch at login",isOn:Binding(get:{ model.login },set:model.setLogin))
        }
    }

    private var appearance:some View {
        Group {
            Section {
                Picker("Theme",selection:$model.appearance) {
                    Text("System").tag(0); Text("Light").tag(1); Text("Dark").tag(2)
                }.pickerStyle(.segmented)
            }
            Section {
                preview.padding(.vertical,5)
                Picker("Compact Mode",selection:$model.compact) {
                    Text("Off").tag(0); Text("Automatic").tag(1); Text("Always").tag(2)
                }
            } footer:{
                Text("Automatic hides the countdown when space is limited. Icon-only and countdown-only displays stay the same.")
            }
            Section("App Icon") {
                HStack(spacing:4) {
                    ForEach(0..<4,id:\.self) { i in
                        let selected = model.variant == i
                        Button { model.variant = i } label: {
                            VStack(spacing:6) {
                                if let url = Bundle.main.url(forResource:["TokenBar","Light","Dark","Mono"][i],withExtension:"icns"),
                                   let icon = NSImage(contentsOf:url) {
                                    Image(nsImage:icon).resizable().frame(width:62,height:62)
                                        .overlay(RoundedRectangle(cornerRadius:15).stroke(selected ? Color.accentColor : .clear,lineWidth:2))
                                }
                                Text(["Original","Light","Dark","Mono"][i]).font(.callout).fontWeight(selected ? .semibold : .regular)
                            }.frame(maxWidth:.infinity).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }.padding(.vertical,6)
            }
        }
    }

    private func hour(_ title:String,_ binding:Binding<Int>) -> some View {
        Picker(title,selection:binding) {
            ForEach(0..<24,id:\.self) { h in Text(String(format:"%02d:00",h)).tag(h) }
        }.labelsHidden().frame(width:84)
    }
    @ViewBuilder private var warnings:some View {
        Section {
            Toggle("Allow notifications",isOn:Binding(get:{ monitor.alertsEnabled },set:monitor.setNotifications))
                .disabled(monitor.requestingAlerts)
            HStack {
                Text(model.delivery.isEmpty ? "Test delivery on this Mac" : model.delivery)
                    .foregroundStyle(.secondary).font(.callout).fixedSize(horizontal:false,vertical:true)
                Spacer()
                Button("Send Test") {
                    model.delivery = "Checking…"
                    monitor.alerts.test(sound:model.sounds) { model.delivery = $0 }
                }.disabled(model.delivery.hasSuffix("…"))
            }
        }
        Section {
            TextField("Warn at % remaining",text:$model.levels,prompt:Text("20, 10, 5")).multilineTextAlignment(.trailing)
            if model.parsed == nil {
                Text("Use numbers from 1 to 99, separated by commas. The last valid levels still apply.").foregroundStyle(.red)
            }
            Toggle("Warn if usage may reach zero before reset",isOn:$model.predict)
            Toggle("Flag unusually fast usage",isOn:$model.spikes)
                .help("At least 10 percentage points and twice the median of five or more prior active hours.")
            Toggle("Notify at scheduled resets",isOn:$model.resets)
            Toggle("Play a sound",isOn:$model.sounds)
        } footer:{ Text("Separate warning levels with commas. Leave blank for no thresholds.") }
        .disabled(!monitor.alertsEnabled)
        Section {
            Toggle("Quiet hours",isOn:$model.quiet)
            if model.quiet {
                LabeledContent("From") {
                    hour("Start hour",$model.from); Text("to"); hour("End hour",$model.to)
                }
                if model.from == model.to { Text("Choose different hours. The last valid schedule still applies.").foregroundStyle(.red) }
            }
            Picker("Time Between Alerts",selection:$model.cooldown) {
                ForEach([0,5,15,30,60],id:\.self) { n in Text(n == 0 ? "None" : "\(n) min").tag(n) }
            }
        } footer:{ Text("Quiet hours use Mac time. The cooldown applies separately to each limit.") }
        .disabled(!monitor.alertsEnabled)
    }

    @ViewBuilder private var diagnostics:some View {
        let data = monitor.snapshot
        Section {
            Label(data.status,systemImage:data.error != nil ? "exclamationmark.triangle" : "waveform.path.ecg")
            LabeledContent("History",value:data.current.title.isEmpty ? "Waiting for data" : data.current.title)
            LabeledContent("Last reading",value:monitor.sample?.time.formatted(date:.abbreviated,time:.shortened) ?? "None")
            LabeledContent("Last check",value:data.checked?.formatted(date:.omitted,time:.standard) ?? "Pending")
        }
        Section {
            LabeledContent("Monitoring",value:monitor.watching ? "File events + periodic checks" : "Periodic checks")
            LabeledContent("History cache",value:data.persistent ? "SQLite" : "In memory")
            LabeledContent("Session files",value:String(data.files))
            LabeledContent("Skipped records",value:String(data.skipped))
            LabeledContent("Last scan",value:ByteCountFormatter.string(fromByteCount:data.bytesRead,countStyle:.file))
        } footer:{
            Text("Unidentified readings stay in separate session histories. Rebuilding the cache leaves your original sessions intact.")
        }
        HStack {
            Button("Check Now") { monitor.manualRefresh() }.keyboardShortcut("r")
            Button("Rebuild Cache") { monitor.rebuildCache() }
            if monitor.busy { ProgressView().controlSize(.small) }
            Spacer()
            Button("Report a Bug…") { model.reportBug = true; model.navigate(6) }
        }.disabled(monitor.busy)
    }

    @ViewBuilder private var feedback:some View {
        Section {
            Picker("Type",selection:$model.reportBug) {
                Text("Report a Bug").tag(true)
                Text("Suggest an Improvement").tag(false)
            }.pickerStyle(.segmented).labelsHidden()
            TextField("Short title",text:$model.subject).labelsHidden()
            VStack(alignment:.leading,spacing:8) {
                Text(model.reportBug ? "What happened? Include steps to reproduce it and what you expected." : "What would you like TokenBar to do?")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                TextEditor(text:$model.details).font(.body).frame(minHeight:118)
                    .padding(5).background(Color(nsColor:.textBackgroundColor),in:RoundedRectangle(cornerRadius:8))
                    .overlay(RoundedRectangle(cornerRadius:8).stroke(.separator))
                    .accessibilityLabel("Feedback details")
            }
            if model.subject.count > 100 || model.details.count > 1000 {
                Text("Use up to 100 characters for the title and 1,000 for details.").foregroundStyle(.orange)
            }
        } footer:{
            Text("Your title, details and TokenBar version will open in a GitHub draft in your browser. Submitted issues are public. Leave out personal data, logs and keys.")
        }
        HStack {
            Link("View existing issues",destination:projectURL.appendingPathComponent("issues"))
            Spacer()
            Button("Review on GitHub…") {
                if let url = model.issueURL { NSWorkspace.shared.open(url) }
            }.disabled(model.issueURL == nil)
        }
    }

    @ViewBuilder private var about:some View {
        Section {
            HStack(spacing:12) {
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:56,height:56)
                VStack(alignment:.leading,spacing:4) {
                    Text("TokenBar \(releaseVersion)").font(.headline)
                    Text("Usage estimates based on local Codex sessions.").font(.callout).foregroundStyle(.secondary)
                }
            }
            HStack {
                Button("About") { monitor.aboutApp() }
                Button("What’s New") { monitor.distribution.showNews() }
                Spacer()
                Button("Show Welcome Tour") {
                    model.welcome = true
                    model.page = 0
                    monitor.presentSettings(model)
                }
            }
        }
        Section("Updates") {
            Toggle("Automatically check for updates",isOn:$model.automatic)
            Toggle("Download and install updates when quitting",isOn:$model.download).disabled(!model.automatic)
            Button("Check for Updates…") { monitor.updateApp() }
        }
        Section("Shortcuts") {
            Text("Use Open URLs with tokenbar://usage, tokenbar://analytics or tokenbar://settings.").textSelection(.enabled)
        }
        Button("Uninstall TokenBar…",role:.destructive) { monitor.uninstall() }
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
