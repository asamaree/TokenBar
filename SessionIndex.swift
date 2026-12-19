import Foundation
import CoreServices
import CryptoKit
import SQLite3

let sessionRoot = (ProcessInfo.processInfo.environment["CODEX_HOME"].map { URL(fileURLWithPath:$0) }
    ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")).appendingPathComponent("sessions")

private func digest(_ text: String) -> String {
    SHA256.hash(data:Data(text.utf8)).prefix(16).map { String(format:"%02x",$0) }.joined()
}

extension Limits {
    var planName: String {
        switch plan_type?.lowercased() {
        case "prolite": return "Pro Lite"
        case "pro": return "Pro"
        case "plus": return "Plus"
        case "free": return "Free"
        case "business", "team", "edu", "enterprise", "go": return plan_type!.capitalized
        default: return "Codex"
        }
    }
}

struct Profile {
    var history = LimitHistory()
    var rows = [UsageRow]()
    var title = ""
}
struct IndexSnapshot {
    var recentFiles = [UInt64:URL]()
    var profiles = [String:Profile]()
    var active = ""
    var files = 0, skipped = 0, bytesRead: Int64 = 0
    var error: String?
    var persistent = false
    var checked: Date?
    var current: Profile { profiles[active] ?? Profile() }
    var keys: [String] { profiles.keys.sorted() }
    var status: String {
        if let error { return error }
        if checked == nil { return "Reading local sessions…" }
        if files == 0 { return "No sessions yet. Send a Codex prompt." }
        if current.history.sample == nil { return "No limit readings yet. Try a Codex prompt." }
        return "Reading local sessions"
    }
}

private struct Entry: Codable {
    let time: Date
    let profile: String
    let limits: Limits?
    let model: String
    let tokens: Int
}
private struct Metadata: Decodable {
    let creator_account_id: String?
    let creator_user_id: String?
    let account_scoped: Bool?
}
private struct Header: Decodable { let type:String; let payload:Metadata }
private struct LogEvent: Decodable {
    let timestamp: String
    let payload: UsagePayload
}
private struct Cursor: Codable {
    var modified = Date.distantPast
    var inode: UInt64 = 0
    var offset: Int64 = 0
    var owner: String?
    var plan: String?
    var shape: [Int]?
    var segment = 0
    var previous = 0
    var model = "Unspecified"
    var entries = [Entry]()
    var skipped = 0

    mutating func consume(_ data:Data, file:String, iso:ISO8601DateFormatter, basic:ISO8601DateFormatter, cutoff:Date) {
        let decoder = JSONDecoder()
        if let header = try? decoder.decode(Header.self,from:data), header.type == "session_meta" {
            let p = header.payload
            let account = p.creator_account_id ?? ""
            let user = p.creator_user_id ?? ""
            if p.account_scoped != false, !account.isEmpty || !user.isEmpty {
                owner = digest(account + "|" + user)
            } else { owner = nil }
            plan = nil
            shape = nil
            return
        }
        guard let event = try? decoder.decode(LogEvent.self,from:data),
              let date = iso.date(from:event.timestamp) ?? basic.date(from:event.timestamp) else {
            skipped += 1
            return
        }
        let p = event.payload
        if let m = p.model, !m.isEmpty { model = String(m.prefix(96)) }
        guard p.type == "token_count" || p.rate_limits != nil else { return }
        var delta = 0
        if let total = p.info?.total_token_usage?.total_tokens, total >= 0, total < 1_000_000_000_000 {
            delta = max(0,total - previous)
            previous = total
        }
        var limits = p.rate_limits
        if let l = limits, (l.limit_id ?? "codex") != "codex" || !l.windows.allSatisfy({
            (1...525600).contains($0.window_minutes) && $0.resets_at >= 0 && $0.resets_at < 32503680000 && (0...100).contains($0.used_percent)
        }) { limits = nil }
        if let l = limits {
            let nextShape = l.windows.map(\.window_minutes).sorted()
            let nextPlan = l.plan_type?.lowercased() ?? plan
            // A resumed session keeps the original creator even across logins.
            if (plan != nil && nextPlan != plan) || (shape != nil && nextShape != shape) {
                owner = nil
                segment += 1
            }
            plan = nextPlan
            shape = nextShape
            limits?.plan_type = plan
        }
        guard date >= cutoff, date <= Date().addingTimeInterval(60), delta > 0 || limits != nil else { return }
        let identity = owner.map { "account-" + $0 } ?? "session-\(file)-\(segment)"
        entries.append(Entry(time:date,profile:identity,limits:limits,model:model,tokens:delta))
    }
}

// One cursor per file. Only numerical readings, model names and opaque keys persist.
private final class CursorDatabase {
    var db: OpaquePointer?
    init?(_ url: URL) {
        do { try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true,attributes:[.posixPermissions:0o700]) }
        catch { return nil }
        guard sqlite3_open(url.path,&db) == SQLITE_OK,
              sqlite3_exec(db,"CREATE TABLE IF NOT EXISTS cursors (key TEXT PRIMARY KEY, payload BLOB NOT NULL)",nil,nil,nil) == SQLITE_OK else { return nil }
    }
    deinit { sqlite3_close(db) }
    func load() -> [String:Cursor] {
        var result = [String:Cursor]()
        var statement:OpaquePointer?
        guard sqlite3_prepare_v2(db,"SELECT key,payload FROM cursors",-1,&statement,nil) == SQLITE_OK else { return result }
        defer { sqlite3_finalize(statement) }
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let name = sqlite3_column_text(statement,0), let bytes = sqlite3_column_blob(statement,1) else { continue }
            let data = Data(bytes:bytes,count:Int(sqlite3_column_bytes(statement,1)))
            result[String(cString:name)] = try? JSONDecoder().decode(Cursor.self,from:data)
        }
        return result
    }
    func set(_ key:String, _ value:Cursor?) -> Bool {
        var statement:OpaquePointer?
        let sql = value == nil ? "DELETE FROM cursors WHERE key=?" : "INSERT OR REPLACE INTO cursors VALUES (?,?)"
        guard sqlite3_prepare_v2(db,sql,-1,&statement,nil) == SQLITE_OK else { return false }
        defer { sqlite3_finalize(statement) }
        let copy = unsafeBitCast(-1,to:sqlite3_destructor_type.self)
        sqlite3_bind_text(statement,1,key,-1,copy)
        if let value {
            guard let data = try? JSONEncoder().encode(value) else { return false }
            _ = data.withUnsafeBytes { sqlite3_bind_blob(statement,2,$0.baseAddress,Int32(data.count),copy) }
        }
        return sqlite3_step(statement) == SQLITE_DONE
    }
}

// Accessed only from the monitor's serial background queue.
final class SessionIndex {
    static var cacheURL: URL {
        FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask)[0]
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "local.ali.TokenBar")
            .appendingPathComponent("history-v1.sqlite")
    }
    let root:URL
    private let cache:URL?
    private var db: CursorDatabase?
    private var cursors = [String:Cursor]()
    private let iso = ISO8601DateFormatter()
    private let basic = ISO8601DateFormatter()
    init(root:URL = sessionRoot,cache:URL? = nil) {
        self.root = root
        self.cache = cache
        iso.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
    }
    func scan(rebuild:Bool = false) -> IndexSnapshot {
        var result = IndexSnapshot()
        result.checked = .now
        if let cache, rebuild || db == nil {
            if rebuild { db = nil; try? FileManager.default.removeItem(at:cache) }
            db = CursorDatabase(cache)
            if let db { cursors = db.load() }
        }
        if rebuild { cursors.removeAll() }
        result.persistent = db != nil
        let cutoff = Date().addingTimeInterval(-61*86400)
        var failed = false
        let fm = FileManager.default
        guard fm.isReadableFile(atPath:root.path),
              let files = fm.enumerator(at:root,includingPropertiesForKeys:[.isRegularFileKey,.isSymbolicLinkKey],options:[.skipsHiddenFiles],errorHandler:{ _,_ in failed = true; return true }) else {
            result.error = "Can’t read sessions. Check Codex access."
            return result
        }
        var seen = Set<String>()
        var recent = [(Date,UInt64,URL)]()
        for case let file as URL in files where file.pathExtension == "jsonl" {
            guard let attrs = try? fm.attributesOfItem(atPath:file.path),
                  attrs[.type] as? FileAttributeType == .typeRegular,
                  let modified = attrs[.modificationDate] as? Date,
                  let size = (attrs[.size] as? NSNumber)?.int64Value,
                  let inode = (attrs[.systemFileNumber] as? NSNumber)?.uint64Value else { continue }
            guard modified >= cutoff else { continue }
            recent.append((modified,inode,file))
            let id = digest(file.path)
            seen.insert(id)
            var cursor = cursors[id] ?? Cursor()
            if cursor.inode != inode || size < cursor.offset || (size == cursor.offset && modified != cursor.modified) {
                cursor = Cursor()
            }
            if size > cursor.offset || cursor.modified != modified {
                guard let f = fopen(file.path,"r") else { failed = true; continue }
                defer { fclose(f) }
                guard fseeko(f,cursor.offset,SEEK_SET) == 0 else { failed = true; continue }
                var line:UnsafeMutablePointer<CChar>?
                var capacity = 0
                defer { free(line) }
                while true {
                    let count = getline(&line,&capacity,f)
                    guard count > 0, let line else { break }
                    result.bytesRead += Int64(count)
                    // Retry a partially written final record on the next change.
                    guard line[count-1] == 10 else { break }
                    cursor.offset += Int64(count)
                    guard count < 524288, strstr(line,"\"token_count\"") != nil || strstr(line,"\"turn_context\"") != nil || strstr(line,"\"session_meta\"") != nil || strstr(line,"\"rate_limits\"") != nil else { continue }
                    cursor.consume(Data(bytes:line,count:count),file:id,iso:iso,basic:basic,cutoff:cutoff)
                }
                if ferror(f) != 0 { failed = true; continue }
                cursor.modified = modified
                cursor.inode = inode
                cursor.entries.removeAll { $0.time < cutoff }
                cursors[id] = cursor
                if db?.set(id,cursor) == false { result.persistent = false }
            }
        }
        if !failed {
            for id in Set(cursors.keys).subtracting(seen) {
                cursors.removeValue(forKey:id)
                if db?.set(id,nil) == false { result.persistent = false }
            }
        } else { result.error = "Some sessions were unreadable. Retrying…" }
        result.files = seen.count
        for (_,inode,file) in recent.sorted(by: { $0.0 > $1.0 }).prefix(4) {
            result.recentFiles[inode] = file
        }
        result.skipped = cursors.values.reduce(0) { $0 + $1.skipped }
        let entries = cursors.values.flatMap(\.entries).filter { $0.time >= cutoff }.sorted {
            $0.time == $1.time ? $0.profile < $1.profile : $0.time < $1.time
        }
        let limitCutoff = Date().addingTimeInterval(-30*86400)
        for e in entries {
            if result.profiles[e.profile] == nil { result.profiles[e.profile] = Profile() }
            if let limits = e.limits, e.time >= limitCutoff {
                result.profiles[e.profile]!.history.append(Sample(time:e.time,limits:limits))
                result.active = e.profile
            }
            if e.tokens > 0 {
                result.profiles[e.profile]!.rows.append(UsageRow(time:e.time,model:e.model,tokens:e.tokens))
            }
        }
        if result.active.isEmpty { result.active = entries.last?.profile ?? "" }
        var counts = [String:Int]()
        for key in result.keys {
            let type = key.hasPrefix("account-") ? "Account" : "Session"
            counts[type,default:0] += 1
            let plan = result.profiles[key]?.history.sample?.limits.planName ?? "Codex"
            result.profiles[key]?.title = "\(type) \(counts[type]!) · \(plan)"
        }
        return result
    }
}

final class SessionWatcher {
    private var stream:FSEventStreamRef?
    private var pending:DispatchWorkItem?
    private var sources = [UInt64:DispatchSourceFileSystemObject]()
    private let changed:()->Void
    init(_ changed:@escaping () -> Void) { self.changed = changed }
    // Directory events can be delayed when Codex keeps a log open. Limit the
    // extra descriptors to recently active files and coalesce bursts of writes.
    func follow(_ files:[UInt64:URL]) {
        for inode in Set(sources.keys).subtracting(files.keys) {
            sources.removeValue(forKey:inode)?.cancel()
        }
        for (inode,file) in files where sources[inode] == nil {
            let fd = open(file.path,O_EVTONLY | O_CLOEXEC | O_NOFOLLOW)
            guard fd >= 0 else { continue }
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor:fd,eventMask:[.extend,.write,.rename,.delete],queue:.main)
            source.setEventHandler { [weak self] in self?.schedule() }
            source.setCancelHandler { close(fd) }
            sources[inode] = source
            source.resume()
        }
    }
    private func schedule() {
        guard pending == nil else { return }
        let next = DispatchWorkItem { [weak self] in
            self?.pending = nil
            self?.changed()
        }
        pending = next
        DispatchQueue.main.asyncAfter(deadline:.now()+1.5,execute:next)
    }
    func start(root:URL) -> Bool {
        if stream != nil { return true }
        guard FileManager.default.fileExists(atPath:root.path) else { return false }
        var context = FSEventStreamContext(version:0,info:Unmanaged.passUnretained(self).toOpaque(),retain:nil,release:nil,copyDescription:nil)
        guard let watcher = FSEventStreamCreate(nil,{ _,context,_,_,_,_ in
            guard let context else { return }
            let owner = Unmanaged<SessionWatcher>.fromOpaque(context).takeUnretainedValue()
            owner.schedule()
        },&context,[root.path] as CFArray,FSEventStreamEventId(kFSEventStreamEventIdSinceNow),1.2,FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents)) else { return false }
        FSEventStreamSetDispatchQueue(watcher,.main)
        guard FSEventStreamStart(watcher) else { FSEventStreamInvalidate(watcher); FSEventStreamRelease(watcher); return false }
        stream = watcher
        return true
    }
    deinit {
        pending?.cancel()
        for source in sources.values { source.cancel() }
        if let stream { FSEventStreamStop(stream); FSEventStreamInvalidate(stream); FSEventStreamRelease(stream) }
    }
}
