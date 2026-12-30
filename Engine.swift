// Reads your contacts and texts off the main thread and hands the counts to the slides.
import Foundation
import Contacts

// [the check for whether you bought the paid slides is left out of the public copy]
final class Engine {
    typealias Send = (String, [Any]) -> Void
    private var recap: Recap?
    private let work = DispatchQueue(label: "recap", qos: .userInitiated)

    func start(_ folder: URL, _ send: @escaping Send) {
        let store = CNContactStore()
        store.requestAccess(for: .contacts) { ok, _ in
            self.work.async { self.read(folder, ok ? store : nil, send) }
        }
    }

    private func read(_ folder: URL, _ store: CNContactStore?, _ send: @escaping Send) {
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        var book = [String: Contact](), own = Set<String>()
        if let s = store {
            let keys: [CNKeyDescriptor] = [CNContactGivenNameKey as CNKeyDescriptor, CNContactFamilyNameKey as CNKeyDescriptor, CNContactNicknameKey as CNKeyDescriptor, CNContactOrganizationNameKey as CNKeyDescriptor, CNContactPhoneNumbersKey as CNKeyDescriptor, CNContactEmailAddressesKey as CNKeyDescriptor]
            func all(_ c: CNContact) -> [String] {
                let phones: [String] = c.phoneNumbers.map { $0.value.stringValue }
                let emails: [String] = c.emailAddresses.map { $0.value as String }
                return (phones + emails).map(addressKey).filter { !$0.isEmpty }
            }
            if let me = try? s.unifiedMeContactWithKeys(toFetch: keys) { own = Set(all(me)) }
            try? s.enumerateContacts(with: CNContactFetchRequest(keysToFetch: keys)) { c, _ in
                var first = c.givenName, last = c.familyName
                if first.isEmpty { first = [c.nickname, c.familyName, c.organizationName].first { !$0.isEmpty } ?? ""; last = "" }
                if !first.isEmpty { for k in all(c) { book[k] = Contact(first: first, last: last) } }
            }
        }
        let found = book
        let r = Recap(year: Config.year, own: own) { found[$0] }
        do {
            try r.read(folder) { p in send("setProgress", [p, r.sent + r.received]) }
            guard r.sent >= 30 else {
                return send("readFailed", ["We only found \(r.sent) texts from \(Config.year) on this Mac. Turn on Messages in iCloud on your iPhone and Mac, let it sync, then try again."])
            }
            recap = r
            var d = r.slides(name: ""); d["name"] = nil
            send("setProgress", [1, r.sent + r.received]); send("setRecap", [d])
        } catch { send("readFailed", [(error as? Problem)?.message ?? "Something went wrong reading your texts. Try again."]) }
    }

    func finish(_ b: [String: Any], _ send: @escaping Send) {
        work.async {
            guard let r = self.recap else { return }
            var d = r.slides(name: b["name"] as? String ?? "You", hidden: Set(b["hidden"] as? [String] ?? []), renames: b["renames"] as? [String: String] ?? [:], swears: b["swears"] as? Bool ?? true)
            d["final"] = true
            send("setRecap", [d])
        }
    }
}
