// Counts everything on the slides. Plain arithmetic, on this Mac.
import Foundation

struct Contact { let first: String, last: String }

final class Person {
    var name = "", last = "", known = false, address = ""
    var out = 0, inc = 0, nightOut = 0, nightIn = 0, laughOut = 0, laughIn = 0, doubles = 0, doublesIn = 0, early = 0, freakOut = 0, freakIn = 0, longestRun = 0, threads = 0, echo = 0
    var freakEmojiOut = [String: Int](), freakEmojiIn = [String: Int]()
    var days = Set<Int>(), groupDays = Set<Int>(), months = [Int](repeating: 0, count: 12)
    var mine = [Int](), theirs = [Int]()
    var total: Int { out + inc }
}
final class Group {
    var name = "", total = 0, out = 0, last = 0, members = [String: Int]()
}
private final class Thread {           // running state for one conversation
    var lastSec = 0, lastMe = false, run = 0, follows = 0, started = false, asked = false
    var waiting: (sec: Int, night: Int)? = nil
    var open: (sec: Int, me: Bool)? = nil, runStart = 0, runAsked = false, lastText = ""
    var myDay = -1, posters = Set<String>()
}

final class Recap {
    let year: Int, calendar: Calendar
    let start: Int, end: Int
    private var dayStarts = [Int]()
    let contact: (String) -> Contact?
    let own: Set<String>

    var people = [String: Person](), groups = [String: Group]()
    var sent = 0, received = 0, groupMessages = 0, work = 0, night = 0, wordTotal = 0, oneWord = 0
    var hours = [Int](repeating: 0, count: 24)
    var words = [String: Int](), ends = [String: Int](), emoji = [String: Int]()
    var doubleHours = [Int](repeating: 0, count: 24)
    var freakSent = 0, freakHours = [Int](repeating: 0, count: 24), freakEmoji = [String: Int](), freakGot = 0, freakEmojiIn = [String: Int]()
    var bestMinute = 0, bestHour = 0, longestText = 0, stretch = 0, peopleDays = [Int: Set<String>]()
    var doubles = 0, triples = 0, replies = [Int](), missYou = 0, loveYou = 0, sorry = 0, lateWyd = 0, nvm = 0, longestWait = 0, thanks = 0
    var firstMessage = Int.max
    // night of the year -> how strongly it looks like a night out, and who answered
    var nightWords = [Int: Double](), nightExtra = [Int: Double](), nightPeople = [Int: [String: Int]]()

    init(year: Int, now: Date = Date(), calendar: Calendar = .current, own: Set<String> = [], contact: @escaping (String) -> Contact?) {
        self.year = year; self.calendar = calendar; self.contact = contact; self.own = own
        let first = calendar.date(from: DateComponents(year: year, month: 1, day: 1))!
        for n in 0...366 { dayStarts.append(Int(calendar.date(byAdding: .day, value: n, to: first)!.timeIntervalSinceReferenceDate)) }
        start = dayStarts[0]
        let stop = Int(calendar.date(from: DateComponents(year: year + 1, month: 1, day: 1))!.timeIntervalSinceReferenceDate)
        end = min(Int(now.timeIntervalSinceReferenceDate), stop - 1)
    }

    private func personKey(_ raw: String) -> String {
        let a = addressKey(raw)
        if a.isEmpty || own.contains(a) { return "" }
        let c = contact(a)
        let full = c.map { ($0.first + " " + $0.last).trimmingCharacters(in: .whitespaces) } ?? ""
        let k = full.isEmpty ? a : "n:" + full.lowercased()        // same name on two numbers is one person
        if people[k] == nil {
            let p = Person(); p.address = a
            if let c = c, !full.isEmpty { p.name = c.first.isEmpty ? c.last : c.first; p.last = c.first.isEmpty ? "" : c.last; p.known = true }
            else { p.name = a.contains("@") ? String(a.split(separator: "@")[0].prefix(14)) : "…" + a.suffix(4) }
            people[k] = p
        }
        return k
    }

    func read(_ folder: URL, progress: (Double) -> Void = { _ in }) throws {
        let db = try MessagesDB(folder: folder)
        var handles = [Int64: String](), direct = [Int64: String](), group = [Int64: String]()
        try db.each("SELECT rowid,id FROM handle") { handles[$0.int(0)] = personKey($0.string(1)) }
        try db.each("SELECT rowid,chat_identifier,style,display_name FROM chat") { r in
            if r.int(2) == 45 { direct[r.int(0)] = personKey(r.string(1)) }
            else {
                let n = r.string(3).trimmingCharacters(in: .whitespacesAndNewlines)
                group[r.int(0)] = n.isEmpty ? "id:\(r.string(1))" : "n:" + n   // same chat split in two counts once
                let k = group[r.int(0)]!
                if groups[k] == nil { groups[k] = Group(); groups[k]!.name = n }
            }
        }
        let ns = Int64(1_000_000_000), from = Int64(start) * ns, to = Int64(end + 1) * ns
        let join = " FROM message m JOIN chat_message_join j ON j.message_id=m.rowid JOIN chat c ON c.rowid=j.chat_id WHERE c.style IN (43,45)" + db.filter
        var expected = 1
        try db.each("SELECT count(*) FROM message WHERE date>=\(from) AND date<\(to)") { expected = max(1, Int($0.int(0))) }
        try db.each("SELECT min(date) FROM message WHERE date>0") { firstMessage = Int($0.int(0) / ns) }
        let has = { (c: String) in db.columns.contains(c) }
        let body = has("attributedBody") ? "m.attributedBody" : "NULL", guid = has("guid") ? "m.guid" : "NULL", origin = has("thread_originator_guid") ? "m.thread_originator_guid" : "NULL"

        var seen = Set<Int64>(), threads = [String: Thread](), authors = [String: String]()
        var day = 0, zoneHour = -1, zone = 0, n = 0
        var minute = (0, 0), hour = (0, 0)
        try db.each("SELECT m.rowid,m.date,j.chat_id,m.handle_id,m.is_from_me,m.text,\(body),\(guid),\(origin)" + join + " AND m.date>=\(from) AND m.date<\(to) ORDER BY m.date,m.rowid") { r in
            guard seen.insert(r.int(0)).inserted else { return }
            n += 1; if n % 4000 == 0 { progress(min(0.98, Double(n) / Double(expected))) }
            var t = r.string(5)
            if t.isEmpty, let b = r.bytes(6) { t = bodyText(b) }
            t = tidy(t)
            guard !t.isEmpty else { return }
            let sec = Int(r.int(1) / ns), chat = r.int(2), me = r.int(4) == 1
            while day < 366, sec >= dayStarts[day + 1] { day += 1 }
            if sec / 900 != zoneHour { zoneHour = sec / 900; zone = calendar.timeZone.secondsFromGMT(for: Date(timeIntervalSinceReferenceDate: Double(sec))) }
            let local = sec + zone, h = (local % 86400) / 3600, late = h < 5
            let weekday = ((local / 86400) + 1) % 7          // 2001-01-01 was a Monday; 0 = Sunday
            let dm = direct[chat], room = dm.map { "d:" + $0 } ?? (group[chat] ?? "?")
            let who = dm ?? (me ? "" : handles[r.int(3)] ?? "")
            let evening = h >= 20 || h < 5, nightOf = h < 5 ? day - 1 : day

            hours[h] += me ? 1 : 0
            if me { sent += 1 } else { received += 1 }
            var laugh = false
            if me {
                if late { night += 1 }
                if (1...5).contains(weekday), h >= 9, h < 17 { work += 1 }
                if sec / 60 != minute.0 { minute = (sec / 60, 0) }; minute.1 += 1; bestMinute = max(bestMinute, minute.1)
                if local / 3600 != hour.0 { hour = (local / 3600, 0) }; hour.1 += 1; bestHour = max(bestHour, hour.1)
                laugh = mine(t, late: late, evening: evening, nightOf: nightOf, direct: dm != nil)
            } else { laugh = isLaugh(t) }

            // your own texts everywhere; other people's only in one-on-one chats
            let f = (me || dm != nil) && freaky(t, late: dm != nil && (h >= 22 || h < 5), mine: me, dm.flatMap { people[$0] })
            if f { if me { freakSent += 1; freakHours[h] += 1 } else { freakGot += 1 } }
            let th: Thread
            if let x = threads[room] { th = x } else { th = Thread(); threads[room] = th }
            if let key = dm {
                if let p = people[key] {
                    let month = self.month(day)
                    if h >= 5, h < 9 { p.early += 1 }
                    p.days.insert(day); p.months[month] += 1
                    if me { p.out += 1; if late { p.nightOut += 1 }; if laugh { p.laughOut += 1 }; peopleDays[day, default: []].insert(key) }
                    else { p.inc += 1; if late { p.nightIn += 1 }; if laugh { p.laughIn += 1 } }
                    if f { if me { p.freakOut += 1 } else { p.freakIn += 1 } }
                    let gap = sec - th.lastSec
                    if !me, th.lastMe, gap <= 15, t == th.lastText { p.echo += 1 }      // a chat with yourself repeats every text back
                    // Speed: someone texts after 10 quiet minutes, how long until the other one answers? Fast back-and-forth doesn't count.
                    let quiet = !th.started || gap >= 600
                    if quiet, th.open == nil, th.started, th.runAsked, th.lastMe != me { th.open = (th.runStart, th.lastMe) }   // a question left hanging
                    if let o = th.open {
                        if o.me != me {
                            let wait = sec - o.sec, oh = ((o.sec + zone) % 86400) / 3600
                            let slept = wait > 7200 && (oh >= 22 || oh < 7)      // don't blame anyone for sleeping
                            if wait <= 43200, !slept { if me { p.mine.append(wait); replies.append(wait) } else { p.theirs.append(wait) } }
                            th.open = nil
                        }
                    } else if quiet { th.open = (sec, me) }
                    if !th.started || th.lastMe != me || gap >= 43200 { th.runStart = sec; th.runAsked = false }
                    if t.contains("?") { th.runAsked = true }
                    if me { th.lastText = t }
                    if th.started, th.lastMe != me {
                        if !me, th.asked, gap <= 60 * 86400 { longestWait = max(longestWait, gap) }
                        th.run = 1; th.follows = 0
                    } else if th.started {
                        if gap < 86400 {
                            th.run += 1
                            if gap >= 1800 { th.follows += 1; if !me { p.doublesIn += 1 } else { p.doubles += 1; doubles += 1; doubleHours[h] += 1; if th.follows == 2 { triples += 1 } } }
                        } else { th.run = 1; th.follows = 0 }
                    } else { th.run = 1 }
                    if me { p.longestRun = max(p.longestRun, th.run); th.asked = t.contains("?") }
                    if evening { nightPeople[nightOf, default: [:]][key, default: 0] += me ? 0 : 1 }
                }
            } else if let g = groups[room] {
                groupMessages += 1; g.total += 1; g.last = max(g.last, sec); if me { g.out += 1 } else if !who.isEmpty { g.members[who, default: 0] += 1 }
                if th.myDay != day { th.myDay = day; th.posters = [] }
                if me { th.posters.insert("me"); for p in th.posters where p != "me" { people[p]?.groupDays.insert(day) } }
                else if !who.isEmpty { th.posters.insert(who); if th.posters.contains("me") { people[who]?.groupDays.insert(day) } }
                // whoever answers first after you gets the credit
                if me { th.waiting = evening ? (sec, nightOf) : nil }
                else if let w = th.waiting, !who.isEmpty { if sec - w.sec < 900 { nightPeople[w.night, default: [:]][who, default: 0] += 1 }; th.waiting = nil }
                let g1 = r.string(7), o = r.string(8)
                if !o.isEmpty, let a = authors[o], a != who { let other = me ? a : (a.isEmpty ? who : ""); if !other.isEmpty { people[other]?.threads += 1 } }
                if !g1.isEmpty { authors[g1] = who }
            }
            th.lastSec = sec; th.lastMe = me; th.started = true
        }
        // emoji reactions (macOS 15 and later) count too
        if has("associated_message_emoji"), has("associated_message_type") {
            try db.each("SELECT m.associated_message_emoji,m.is_from_me,j.chat_id,m.date FROM message m JOIN chat_message_join j ON j.message_id=m.rowid WHERE m.associated_message_type=2006 AND m.associated_message_emoji IS NOT NULL AND m.date>=\(from) AND m.date<\(to) GROUP BY m.rowid") { r in
                let e = r.string(0), me = r.int(1) == 1
                guard let c = e.first, flirty(c) else { return }
                let p = direct[r.int(2)].flatMap { people[$0] }
                if me {
                    let sec = Int(r.int(3) / ns)
                    freakSent += 1; freakEmoji[e, default: 0] += 1; p?.freakOut += 1; p?.freakEmojiOut[e, default: 0] += 1
                    freakHours[((sec + calendar.timeZone.secondsFromGMT(for: Date(timeIntervalSinceReferenceDate: Double(sec)))) % 86400) / 3600] += 1
                } else if direct[r.int(2)] != nil { p?.freakIn += 1; p?.freakEmojiIn[e, default: 0] += 1; freakGot += 1; freakEmojiIn[e, default: 0] += 1 }
            }
        }
        progress(1)
    }

    /// Drops attachment placeholders and outer spaces, skipping the work when there are none.
    private func tidy(_ t: String) -> String {
        var u = t; u.makeContiguousUTF8()
        let edges = (u.utf8.first ?? 33) <= 32 || (u.utf8.last ?? 33) <= 32
        let marker = u.utf8.contains(0xEF)
        if !edges && !marker { return u }
        return u.replacingOccurrences(of: "\u{fffc}", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private func month(_ day: Int) -> Int { monthOf[min(max(day, 0), 365)] }
    private lazy var monthOf: [Int] = (0...365).map { day in
        calendar.component(.month, from: Date(timeIntervalSinceReferenceDate: Double(dayStarts[day] + 43200))) - 1
    }

    // MARK: words
    private func isLaugh(_ t: String) -> Bool {
        // quick look at the raw bytes first, since most texts have no laugh in them
        var a: UInt8 = 0, b: UInt8 = 0, c: UInt8 = 0, maybe = false
        for x in t.utf8 {
            if a == 0xF0, b == 0x9F, (c == 0x98 && (x == 0x82 || x == 0xAD)) || (c == 0x92 && x == 0x80) || (c == 0xA4 && x == 0xA3) { return true }
            let y = x | 32, z = c | 32, w = b | 32
            if y == 108 && z == 111 && w == 108 { maybe = true }          // lol
            if y == 97 && z == 109 && w == 108 { maybe = true }           // lma
            if y == 102 && z == 109 && w == 108 { maybe = true }          // lmf
            if z == 104 && (y == 97 || y == 101) && (w == 97 || w == 101) { maybe = true }   // aha, ehe
            a = b; b = c; c = x
        }
        return maybe && tokens(t).contains(where: laughWord)
    }
    private func laughWord(_ w: String) -> Bool {
        if w == "lol" || w == "lmao" || w == "lmfao" || w == "haha" { return true }
        guard w.count > 3 else { return false }
        if w.hasPrefix("lm"), w.hasSuffix("o"), w.allSatisfy({ "lmfao".contains($0) }) { return true }
        if w.hasPrefix("lol"), w.allSatisfy({ "lo".contains($0) }) { return true }
        return w.hasPrefix("haha") && w.allSatisfy { "ha".contains($0) } || w.hasPrefix("hehe") && w.allSatisfy { "he".contains($0) }
    }
    func tokens(_ t: String) -> [String] {
        var out = [String](), cur = ""
        for piece in t.lowercased().split(whereSeparator: { $0.isWhitespace }) {
            if piece.contains("://") || piece.hasPrefix("www.") { continue }
            for c in piece {
                if c.isLetter || c.isNumber { cur.append(c) } else if c == "'" || c == "’", !cur.isEmpty { cur.append("'") }
                else if !cur.isEmpty { out.append(cur); cur = "" }
            }
            if !cur.isEmpty { while cur.hasSuffix("'") { cur.removeLast() }; if !cur.isEmpty { out.append(cur) }; cur = "" }
        }
        return out
    }
    private func mine(_ t: String, late: Bool, evening: Bool, nightOf: Int, direct: Bool) -> Bool {
        let w = tokens(t)
        wordTotal += w.count; longestText = max(longestText, w.count)
        if w.count == 1 { oneWord += 1 }
        for x in w { words[x, default: 0] += 1 }
        if let l = w.last { ends[l, default: 0] += 1 }
        var last: Character = " ", run = 0, laugh = false, longest = 0
        for c in t {
            if c.isLetter { run = c == last ? run + 1 : 1; longest = max(longest, run) } else { run = 0 }
            last = c
            if let s = c.unicodeScalars.first, s.value > 0x203B, s.properties.isEmojiPresentation || (s.properties.isEmoji && c.unicodeScalars.count > 1) {
                var u = String.UnicodeScalarView(); for x in c.unicodeScalars where !(0x1F3FB...0x1F3FF).contains(x.value) { u.append(x) }
                let e = String(u)
                if !"⬛⬜🟩🟨🟧🟦🟥".contains(e) { emoji[e, default: 0] += 1 }
                if "😂😭💀🤣".contains(e) { laugh = true }
            }
        }
        stretch = max(stretch, longest)
        if !laugh { laugh = w.contains(where: laughWord) }
        let s = " " + w.joined(separator: " ") + " "
        func n(_ p: [String]) -> Int { p.reduce(0) { $0 + s.components(separatedBy: " " + $1 + " ").count - 1 } }
        if s.contains("miss ") { missYou += n(["miss you", "miss u", "miss ya"]) }
        if s.contains("love") || s.contains("ily") { loveYou += n(["love you", "love u", "love ya", "ily"]) }
        if s.contains("sorry") { sorry += n(["sorry"]) }
        if s.contains(" nvm ") || s.contains(" nevermind ") { nvm += 1 }
        if s.contains("than") { thanks += n(["thanks", "thank you", "thank u", "thankyou"]) }
        if late, direct, s.contains(" wyd ") || s.contains(" you up ") || s.contains(" u up ") || s.contains(" wya ") { lateWyd += 1 }
        if evening {
            var strong = 0.0
            for x in w where Lists.drunk.contains(x) { strong += 1 }
            for p in Lists.drunkPhrases where s.contains(" " + p + " ") { strong += 1 }
            for p in ["not drunk", "wasn't drunk", "not even drunk", "never drinking", "drunk driving", "is he drunk", "are you drunk", "are u drunk", "r u drunk", "u drunk", "you drunk"] where s.contains(" " + p + " ") { strong -= 1 }
            if strong > 0 { nightWords[nightOf, default: 0] += min(strong, 2) }
            var extra = 0.0
            if longest >= 4 { extra += 0.3 }
            if late { extra += 0.02; if s.contains(" love you ") || s.contains(" love u ") || s.contains(" miss you ") || s.contains(" miss u ") { extra += 0.5 } }
            if extra > 0 { nightExtra[nightOf, default: 0] += extra }
        }
        return laugh
    }

    /// Flirty emojis and a short list of words. Counts a text once however many it has.
    private func flirty(_ c: Character) -> Bool { c.unicodeScalars.contains { Lists.freakEmoji.contains($0) } }      // also finds 💋 inside the kissing couple
    private func freaky(_ t: String, late: Bool, mine: Bool, _ p: Person?) -> Bool {
        var hit = false
        if t.utf8.contains(0xF0) {
            for c in t where flirty(c) { hit = true; let e = String(c); if mine { freakEmoji[e, default: 0] += 1; p?.freakEmojiOut[e, default: 0] += 1 } else { freakEmojiIn[e, default: 0] += 1; p?.freakEmojiIn[e, default: 0] += 1 } }
        }
        if hit { return true }
        let l = t.lowercased()
        guard Lists.freakHints.contains(where: l.contains), !Lists.notFreaky.contains(where: l.contains) else { return false }
        let w = tokens(t), s = " " + w.joined(separator: " ") + " "
        if w.contains(where: Lists.freak.contains) { return true }
        return (Lists.freakPhrases + (late ? Lists.freakLate : [])).contains { s.contains(" " + $0 + " ") }
    }

    // MARK: slides
    private func median(_ a: [Int]) -> Int { let b = a.sorted(); return b.isEmpty ? -1 : (b[(b.count - 1) / 2] + b[b.count / 2]) / 2 }
    private let longMonths = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
    private let shortMonths = ["Jan", "Feb", "March", "April", "May", "June", "July", "Aug", "Sept", "Oct", "Nov", "Dec"]
    let minimumReplies = 20

    /// Everything the slides get, and nothing else. No message text is in here. `hidden` people never appear by name; `renames` gives names to unsaved numbers.
    func slides(name: String, hidden: Set<String> = [], renames: [String: String] = [:], swears: Bool = true) -> [String: Any] {
        func dm(_ k: String) -> Person { people[k]! }
        let saved = people.values.filter { $0.known && $0.total > 0 }.count >= 3
        func named(_ k: String) -> Bool { !saved || dm(k).known || renames[k] != nil }   // skip unsaved numbers in side lists
        let real = people.keys.filter { !hidden.contains($0) && dm($0).out >= 3 && dm($0).inc >= 3 && dm($0).echo * 2 < dm($0).inc }
        let ranked = real.sorted { dm($0).total != dm($1).total ? dm($0).total > dm($1).total : $0 < $1 }
        // two people with one first name get a last initial
        var firsts = [String: Int](); for k in people.keys where dm(k).known && dm(k).total + dm(k).groupDays.count >= 20 { firsts[dm(k).name.lowercased(), default: 0] += 1 }
        func label(_ k: String) -> String {
            if let r = renames[k]?.trimmingCharacters(in: .whitespacesAndNewlines), !r.isEmpty { return String(r.prefix(18)) }
            let p = dm(k)
            let n = p.known && (firsts[p.name.lowercased()] ?? 0) > 1 && !p.last.isEmpty ? p.name + " " + p.last.prefix(1) + "." : p.name
            return String(n.prefix(18))
        }
        func top<T: Comparable>(_ n: Int, _ keys: [String], _ v: (String) -> T, asc: Bool = false) -> [String] {
            Array(keys.sorted { let a = v($0), b = v($1); return a != b ? (asc ? a < b : a > b) : $0 < $1 }.prefix(n))
        }
        let begins = max(start, firstMessage == Int.max ? start : firstMessage)
        let days = max(1, (end - begins) / 86400 + 1)
        var d: [String: Any] = ["name": name, "days": days, "sent": sent, "received": received, "perDay": (sent + received) / days, "hours": hours, "work": work, "night": night]
        if begins > start + 14 * 86400 { let c = calendar.dateComponents([.month, .day], from: Date(timeIntervalSinceReferenceDate: Double(begins))); d["since"] = "\(longMonths[c.month! - 1]) \(c.day!)" }

        // words that are really yours: common English, names and slurs are left out
        let names = Set(people.values.filter { $0.known }.flatMap { [$0.name.lowercased(), $0.last.lowercased()] })
        let mineWords = words.filter { w, c in c >= 5 && w.count > 1 && !Lists.common.contains(w) && !Lists.never.contains(w) && (swears || !Lists.isSwear(w)) && !names.contains(w) && w.allSatisfy { $0.isLetter || $0 == "'" } }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
        if mineWords.count >= 5 { d["topWord"] = ["word": mineWords[0].key, "count": mineWords[0].value, "decoys": mineWords[1..<5].map { $0.key }, "end": ends[mineWords[0].key] ?? 0] as [String: Any] }
        d["emoji"] = emoji.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(5).map { [$0.key, $0.value] as [Any] }
        d["bests"] = [[bestMinute, "texts in one minute"], [bestHour, "texts in one hour"], [peopleDays.values.map { $0.count }.max() ?? 0, "people texted in one day"], [longestText, "words in a single text"], [stretch, "of the same letter in a row"]] as [[Any]]

        d["people"] = ranked.prefix(5).map { [label($0), dm($0).total] as [Any] }
        d["top"] = ranked.prefix(12).map { ["id": $0, "name": label($0)] }
        d["unknown"] = ranked.prefix(5).filter { !dm($0).known && renames[$0] == nil }.map { k -> [String: Any] in ["id": k, "name": dm(k).address, "n": dm(k).total] }
        d["ranks"] = [0, 1, 4, 5, 9].filter { $0 < ranked.count }.map { label(ranked[$0]) }
        if let f = ranked.first { let p = dm(f); d["friend"] = ["name": label(f), "n": p.total, "laughs": p.laughIn + p.laughOut, "night": p.nightIn + p.nightOut] as [String: Any] }
        // [paid slide: ranking left out of the public copy]
        let runs = top(4, real.filter { dm($0).longestRun >= 3 }) { dm($0).longestRun }
        if let f = runs.first { d["run"] = ["name": label(f), "n": dm(f).longestRun, "others": runs.dropFirst().map { [label($0), dm($0).longestRun] as [Any] }] as [String: Any] }

        // reply speed
        let quick = real.filter { named($0) && dm($0).mine.count >= minimumReplies && dm($0).theirs.count >= minimumReplies }
        // [paid slide: ranking left out of the public copy]
        d["reply"] = max(0, median(replies))

        // down bad
        var lines = [[Any]]()
        for (l, v) in [("“miss you”", missYou), ("“sorry”", sorry), ("“wyd” after midnight", lateWyd)] where v > 0 { lines.append([l, v]) }
        if longestWait >= 3600 { lines.append(["longest wait for an answer", longestWait >= 2 * 86400 ? "\(longestWait / 86400) days" : "\(longestWait / 3600) hours"]) }
        for (l, v) in [("“love you”", loveYou), ("“nvm”", nvm), ("“thank you”", thanks)] where v > 0 && lines.count < 4 { lines.append([l, v]) }
        // [paid slide: ranking left out of the public copy]
        let peak = doubleHours.firstIndex(of: doubleHours.max()!)!
        let weak = doubles >= 10 ? "\(peak % 12 == 0 ? 12 : peak % 12) \(peak < 12 ? "AM" : "PM")" : ""
        d["down"] = ["double": doubles, "triple": triples, "lines": lines, "hour": weak] as [String: Any]

        // group chats
        func title(_ g: Group) -> String {
            if !g.name.isEmpty { return String(g.name.prefix(24)) }
            let m = g.members.keys.filter { !hidden.contains($0) && people[$0] != nil }.sorted { g.members[$0]! > g.members[$1]! }.prefix(2).map(label)
            return m.isEmpty ? "Unnamed chat" : m.joined(separator: ", ") + (g.members.count > 2 ? " +\(g.members.count - 2)" : "")
        }
        let live = groups.values.filter { $0.total > 0 }.sorted { $0.total != $1.total ? $0.total > $1.total : $0.name < $1.name }
        let cutoff = end - 90 * 86400
        let dead: [Group] = live.filter { $0.last < cutoff }
        let buddies = top(5, people.keys.filter { !hidden.contains($0) && named($0) && dm($0).threads > 0 }) { dm($0).threads }
        let pct = sent + received == 0 ? 0.0 : (Double(groupMessages) * 1000 / Double(sent + received)).rounded() / 10
        let topGroups: [[Any]] = live.prefix(5).map { [title($0), $0.total] }
        let buddyRows: [[Any]] = buddies.map { [label($0), dm($0).threads] }
        let graves: [[Any]] = dead.filter { $0.total >= 10 }.prefix(6).map { g in
            let m = calendar.component(.month, from: Date(timeIntervalSinceReferenceDate: Double(g.last)))
            return [title(g), g.total, shortMonths[m - 1]]
        }
        let gc: [String: Any] = ["pct": pct, "total": live.count, "silent": live.filter { $0.out == 0 }.count, "dead": dead.count, "top": topGroups, "buddies": buddyRows, "graves": graves]
        d["gc"] = gc

        // nights out: only nights where you said it yourself
        let nights = nightWords.mapValues { $0 }.reduce(into: [Int: Double]()) { $0[$1.key] = $1.value * 2 + min(nightExtra[$1.key] ?? 0, 4) }
        var crew = [String: Int](), week = [Double](repeating: 0, count: 7)
        for (n, s) in nights {
            let date = Date(timeIntervalSinceReferenceDate: Double(dayStarts[max(0, n)] + 43200))
            week[calendar.component(.weekday, from: date) - 1] += s
            for (p, c) in nightPeople[n] ?? [:] where c > 0 && !hidden.contains(p) && named(p) { crew[p, default: 0] += 5 + min(c, 20) }
        }
        let dayNames = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
        let crewNames: [String] = top(5, Array(crew.keys), { (k: String) -> Int in crew[k] ?? 0 }).map(label)
        let weekOrder: [Int] = (0..<7).filter { week[$0] > 0 }.sorted { week[$0] > week[$1] }
        let nightNames: [String] = weekOrder.prefix(5).map { dayNames[$0] }
        var drunk: [String: Any] = ["count": nights.count, "said": words["drunk"] ?? 0, "friends": crewNames, "nights": nightNames]
        if let b = nights.max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key })?.key {
            let c = calendar.dateComponents([.month, .day], from: Date(timeIntervalSinceReferenceDate: Double(dayStarts[max(0, b)] + 43200)))
            drunk["day"] = "\(shortMonths[c.month! - 1]) \(c.day!)"
        }
        d["drunk"] = drunk

        // Freak Report: a level from how often you flirt. Only shown to people who say they are 18 or older
        if freakSent >= 3, sent > 0 {
            let rate = Double(freakSent) * 1000 / Double(sent), sure = min(1, (Double(freakSent) / 25).squareRoot())
            let level = min(99, max(3, Int((100 * (1 - exp(-rate / 2)) * sure).rounded())))
            let labels = [(10, "Church mouse"), (30, "PG-13"), (55, "Flirting with danger"), (80, "Certified freak"), (100, "Straight to horny jail")]
            func ranked(_ m: [String: Int]) -> [[Any]] { m.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(5).map { [$0.key, $0.value] } }
            let fh = freakHours.firstIndex(of: freakHours.max()!)!
            let freak: [String: Any] = ["level": level, "label": labels.first { level < $0.0 }!.1, "sent": freakSent, "hour": "\(fh % 12 == 0 ? 12 : fh % 12) \(fh < 12 ? "AM" : "PM")",
                                        "emoji": ranked(freakEmoji), "got": freakGot, "emojiIn": ranked(freakEmojiIn)]
            // [paid slide: ranking left out of the public copy]
            d["freak"] = freak
        }

        // Awards always go to the real winner. Your #1 only gets the first, and nobody gets more than two.
        var awards = [[String]](), wins = [String: Int]()
        func f(_ n: Int) -> String { let x = NumberFormatter(); x.numberStyle = .decimal; x.groupingSeparator = ","; return x.string(from: NSNumber(value: n)) ?? "\(n)" }
        func award(_ t: String, _ k: String?, _ detail: String) { if awards.count < 8, let k = k, (wins[k] ?? 0) < 2 { wins[k, default: 0] += 1; awards.append([t, label(k), detail]) } }
        func best(_ keys: [String], _ v: @escaping (Person) -> Int, min: Int = 1) -> String? { top(1, keys.filter { v(dm($0)) >= min }) { v(dm($0)) }.first }
        let rest = real.filter { $0 != ranked.first && named($0) }
        if let k = ranked.first { award("Most valuable texter", k, f(dm(k).total) + " messages") }
        let speeds = Dictionary(uniqueKeysWithValues: quick.filter { $0 != ranked.first }.map { ($0, median(dm($0).theirs)) })
        if let k = top(1, Array(speeds.keys), { speeds[$0]! }, asc: true).first { let x = speeds[k]!; award("Fastest responder", k, x < 60 ? "\(x)-second reply" : "\(x / 60)-minute reply") }
        let crowd = people.keys.filter { !hidden.contains($0) && named($0) && $0 != ranked.first }
        if let k = best(crowd, { $0.groupDays.count }, min: 5) { award("Group chat soulmate", k, "\(dm(k).groupDays.count) days together") }
        if let k = best(crowd, { $0.threads }, min: 3) { award("Biggest reply guy", k, f(dm(k).threads) + " replies") }
        if let k = best(rest, { $0.laughOut }, min: 5) { award("Comedy award", k, f(dm(k).laughOut) + " laughs from you") }
        if let k = best(rest, { $0.days.count }, min: 5) { award("Most consistent", k, "\(dm(k).days.count) days") }
        if let k = best(rest, { $0.nightIn + $0.nightOut }, min: 5) { award("Late night pick", k, f(dm(k).nightIn + dm(k).nightOut) + " after midnight") }
        if let k = top(1, rest.filter { dm($0).total >= 60 }, { abs(dm($0).out - dm($0).inc) * 1000 / dm($0).total }, asc: true).first { award("Most balanced", k, "You \(f(dm(k).out)), them \(f(dm(k).inc))") }
        if let k = best(rest, { $0.doublesIn }, min: 3) { award("Can’t be ignored", k, f(dm(k).doublesIn) + " double texts") }
        if let k = best(rest, { $0.early }, min: 5) { award("Early bird", k, f(dm(k).early) + " before 9 AM") }
        if let k = best(rest, { $0.inc - $0.out }, min: 20) { award("Biggest yapper", k, f(dm(k).inc) + " sent to you") }
        d["awards"] = awards

        let slang: Int = Lists.slang.reduce(0) { (n: Int, w: String) -> Int in n + (words[w] ?? 0) }
        var lang = ["words": wordTotal, "slang": slang, "oneWord": oneWord, "thanks": thanks]
        for w in ["u", "you", "lowkey"] { lang[w] = words[w] ?? 0 }
        lang["joy"] = emoji["😂"] ?? 0; lang["sob"] = emoji["😭"] ?? 0; lang["skull"] = emoji["💀"] ?? 0
        d["lang"] = lang
        return d
    }
}
