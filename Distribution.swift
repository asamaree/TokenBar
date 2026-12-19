import Cocoa
import SwiftUI
import CoreSpotlight
import Sparkle

let releaseVersion = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "1.5"
let projectURL = URL(string:"https://github.com/asamaree/TokenBar")!

final class Distribution: NSObject {
    lazy var controller = SPUStandardUpdaterController(startingUpdater:true,updaterDelegate:nil,userDriverDelegate:nil)
    var about:NSWindow?
    var news:NSWindow?
    func start(_ existing:Bool) {
        _ = controller
        let last = defaults.string(forKey:"releaseSeen")
        if existing && last != releaseVersion {
            DispatchQueue.main.asyncAfter(deadline:.now()+0.6) { self.showNews() }
        }
        defaults.set(releaseVersion,forKey:"releaseSeen")
    }
    func present(_ window:inout NSWindow?,title:String,news:Bool) {
        if window == nil {
            let w = NSWindow(contentRect:NSRect(x:0,y:0,width:440,height:390),styleMask:[.titled,.closable],backing:.buffered,defer:false)
            w.title = title
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView:ReleaseView(distribution:self,news:news))
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps:true)
        window?.makeKeyAndOrderFront(nil)
    }
    @objc func showAbout() { present(&about,title:"About TokenBar",news:false) }
    @objc func showNews() { present(&news,title:"What’s New in TokenBar",news:true) }
    @objc func check() {
        NSApp.activate(ignoringOtherApps:true)
        controller.checkForUpdates(nil)
    }
}
struct ReleaseView:View {
    let distribution:Distribution
    let news:Bool
    var body:some View {
        VStack(spacing:14) {
            Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:76,height:76)
            Text(news ? "What’s new in \(releaseVersion)" : "TokenBar \(releaseVersion)").font(.title.bold())
            if news {
                VStack(alignment:.leading,spacing:14) {
                    Label("View separate account and session histories in Analytics.",systemImage:"person.2")
                    Label("Check your safe hourly pace and forecast confidence.",systemImage:"gauge.with.dots.needle.67percent")
                    Label("Preview the menu bar, choose a theme and send feedback in Settings.",systemImage:"paintbrush")
                    Label("Monitor file changes and check the local cache in Diagnostics.",systemImage:"stethoscope")
                }.fixedSize(horizontal:false,vertical:true)
                Button("Done") { distribution.news?.close() }.keyboardShortcut(.defaultAction)
            } else {
                Text("A menu bar companion for Codex on Apple Silicon. Usage calculations stay on your Mac. Update checks contact GitHub.").multilineTextAlignment(.center)
                HStack {
                    Link("GitHub",destination:projectURL)
                    Button("What’s New") { distribution.showNews() }
                    Button("Check for Updates…") { distribution.check() }
                }
                Button("Sparkle license") {
                    if let file = Bundle.main.url(forResource:"Sparkle-License",withExtension:"txt") { NSWorkspace.shared.open(file) }
                }.buttonStyle(.link)
                Text("Independent software. Not affiliated with OpenAI.").font(.caption).foregroundStyle(.secondary)
            }
        }.padding(26).frame(width:440,height:390)
    }
}
extension Monitor {
    @objc func aboutApp() { distribution.showAbout() }
    @objc func updateApp() { distribution.check() }
    func uninstall() {
        let prompt = NSAlert()
        prompt.messageText = "Uninstall TokenBar?"
        prompt.informativeText = "Move this copy of TokenBar to the Trash and clear its settings, update cache, login item, Spotlight entries and notifications. Codex sessions and exported reports stay on your Mac."
        prompt.addButton(withTitle:"Cancel")
        prompt.addButton(withTitle:"Uninstall").hasDestructiveAction = true
        guard prompt.runModal() == .alertSecondButtonReturn else { return }
        let fm = FileManager.default
        let url = Bundle.main.bundleURL
        guard url.lastPathComponent == "TokenBar.app",let id = Bundle.main.bundleIdentifier,
              id == "local.ali.TokenBar", !distribution.controller.updater.sessionInProgress else {
            let a = NSAlert(); a.messageText = "Finish any active update and run the installed TokenBar.app before uninstalling."; a.runModal(); return
        }
        let wasEnabled = login.status == .enabled
        do {
            if wasEnabled || login.status == .requiresApproval { try login.unregister() }
            try fm.trashItem(at:url,resultingItemURL:nil)
        } catch {
            if wasEnabled && login.status != .enabled { try? login.register() }
            NSAlert(error:error).runModal()
            return
        }
        alerts.center.removeAllPendingNotificationRequests()
        alerts.center.removeAllDeliveredNotifications()
        defaults.removePersistentDomain(forName:id)
        defaults.synchronize()
        for relative in ["Caches/"+id,"HTTPStorages/"+id,"Saved Application State/"+id+".savedState","Application Support/"+id] {
            let item = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library").appendingPathComponent(relative)
            if fm.fileExists(atPath:item.path) {
                do { try fm.trashItem(at:item,resultingItemURL:nil) } catch { NSAlert(error:error).runModal() }
            }
        }
        CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers:[id]) { _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }
}
