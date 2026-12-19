import Cocoa
import CoreSpotlight
import UniformTypeIdentifiers

extension Monitor {
    func indexActions() {
        let actions = [("analytics","TokenBar Analytics"),("usage","TokenBar Usage"),("settings","TokenBar Settings")]
        let items = actions.map { key,title in
            let attributes = CSSearchableItemAttributeSet(contentType:.item)
            attributes.title = title
            attributes.contentDescription = "Open \(title) for local Codex usage."
            attributes.keywords = ["Codex","TokenBar","usage",key]
            return CSSearchableItem(uniqueIdentifier:key,domainIdentifier:"local.ali.TokenBar",attributeSet:attributes)
        }
        CSSearchableIndex.default().indexSearchableItems(items) { error in
            if CommandLine.arguments.contains("--verify-panel") { print("Spotlight",error?.localizedDescription ?? "indexed"); fflush(stdout) }
        }
    }
    func application(_ application:NSApplication,continue activity:NSUserActivity,restorationHandler:@escaping ([NSUserActivityRestoring])->Void) -> Bool {
        guard let key = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String,
              ["analytics","usage","settings"].contains(key),let url = URL(string:"tokenbar://"+key) else { return false }
        self.application(application,open:[url])
        return true
    }
}
