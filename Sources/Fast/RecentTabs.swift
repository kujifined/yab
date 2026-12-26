import AppKit
import Combine

/// Local search, including words typed with the other keyboard layout active.
struct RecentSearch: Equatable, Sendable {
    let text: String
    let alternate: String
    var scope: String?
    var patterns: [String] = []

    private static let english = Array("\u{60}qwertyuiop[]asdfghjkl;'zxcvbnm,./")
    private static let russian = Array("ёйцукенгшщзхъфывапролджэячсмитьбю.")
    private static let toEnglish = Dictionary(uniqueKeysWithValues: zip(russian, english))
    private static let toRussian = Dictionary(uniqueKeysWithValues: zip(english, russian))

    static func path(_ raw: String) -> String {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, let u = URL(string: s.contains("://") ? s : "https://" + s),
              let host = u.host() else { return "" }
        var result = (host + u.path(percentEncoded: false)).lowercased()
        while result.last == "/" { result.removeLast() }
        return result
    }

    /// One prefix per line, followed by any number of host or path fragments.
    init(_ raw: String, rules: String = "") {
        var query = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let key = query.split(whereSeparator: \.isWhitespace).first {
            for line in rules.split(whereSeparator: \.isNewline) {
                let parts = line.lowercased().split { $0.isWhitespace || $0 == "," }
                guard parts.first == key else { continue }
                let matches = parts.dropFirst().map { Self.path(String($0)) }.filter { !$0.isEmpty }
                guard !matches.isEmpty else { continue }
                scope = String(key)
                patterns = matches
                query = String(query.dropFirst(key.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                break
            }
        }
        text = query
        let map = query.contains(where: { Self.toEnglish[$0] != nil && $0 != "." }) ? Self.toEnglish : Self.toRussian
        alternate = String(query.map { map[$0] ?? $0 })
    }

    func matches(_ string: String) -> Bool {
        guard !text.isEmpty else { return true }
        let lower = string.lowercased()
        return lower.contains(text) || (alternate != text && lower.contains(alternate))
    }

    func accepts(_ title: String, _ url: String) -> Bool {
        if !patterns.isEmpty {
            let path = Self.path(url)
            guard patterns.contains(where: { path.contains($0) }) else { return false }
        }
        return matches(title) || matches(url.removingPercentEncoding ?? url)
    }

    /// Return the recent slice immediately, then widen to the whole profile after typing settles.
    func history(_ visits: [String: Visit], skipping: Set<String>, limit: Int) -> [Visit] {
        guard limit > 0 else { return [] }
        var found: [Visit] = []
        for v in visits.values {
            if Task.isCancelled { return [] }
            guard v.count > 0, !skipping.contains(v.url),
                  found.count < limit || v.last > found[limit - 1].last,
                  accepts(v.title, v.url) else { continue }
            let at = found.firstIndex { $0.last < v.last } ?? found.count
            found.insert(v, at: at)
            if found.count > limit { found.removeLast() }
        }
        return found
    }
}

struct RecentOptions: Codable, Equatable {
    var rules = ""
    var hints = true
    var limitTabs = false
    var maximum = 10
    var avoidDuplicates = false
    var closeOlder = false
    var reorder = false
    var reverse = false
    var delay = 500
    var excluded = ""

    static let key = "recentTabs.options"
    static func read() -> Self {
        guard let data = Store.settings.data(forKey: key) else { return Self() }
        return (try? JSONDecoder().decode(Self.self, from: data)) ?? Self()
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) { Store.settings.set(data, forKey: Self.key) }
    }
}

@MainActor
final class RecentTabsModel: ObservableObject {
    enum Group: String { case tabs = "Recent Tabs", bookmarks = "Bookmarks", history = "History" }
    struct Row: Identifiable {
        let id: String
        let group: Group
        let title: String
        let url: URL?
        var tab: Tab?
        var folder: [Bookmark]?
        var host: String {
            guard let url else { return folder == nil ? "" : "Folder" }
            return url.host().map { IDN.shown($0.hasPrefix("www.") ? String($0.dropFirst(4)) : $0) } ?? url.lastPathComponent
        }
    }

    weak var owner: Browser?
    @Published private(set) var showing = false
    @Published var editing = false
    @Published var query = "" { didSet { if query != oldValue && showing { expanded.removeAll(); refresh() } } }
    @Published var selection = 0
    @Published var options = RecentOptions.read()
    @Published private(set) var rows: [Row] = []
    @Published private(set) var feedback = ""
    @Published var focus = 0
    private(set) var search = RecentSearch("")
    private var expanded = Set<UUID>()
    private var lookup: Task<Void, Never>?
    private var notice: Task<Void, Never>?
    private var atOpen = NSPoint.zero
    private var privateMode = false
    var selected: Row? { rows.indices.contains(selection) ? rows[selection] : nil }

    func toggle(in browser: Browser) {
        if showing { dismiss(); return }
        guard !Keymap.shared.recording else { return }
        owner = browser
        browser.cancelSwitch()
        if browser.fieldShowing { browser.close() }
        if browser.finding { browser.closeFind() }
        privateMode = browser.privateBrowsing
        // A space that has not been visited since launch can still have
        // saved tabs. Restore its row without switching to it or loading pages.
        if !privateMode, browser.spacesShown, !browser.blank {
            for space in browser.spaces where space.id != browser.spaceID && browser.parked[space.id] == nil {
                browser.parked[space.id] = browser.loadRow(space.id)
            }
        }
        query = ""
        options = .read()
        atOpen = NSEvent.mouseLocation
        showing = true
        refresh()
    }

    func dismiss(restore: Bool = true) {
        guard showing else { return }
        if editing { saveOptions() }
        showing = false
        editing = false
        lookup?.cancel()
        notice?.cancel()
        rows = []
        query = ""
        expanded = []
        feedback = ""
        if restore, let browser = owner, let window = BrowserWindows.shared.window(for: browser), window.isKeyWindow {
            if browser.fieldShowing { browser.askFocus() }
            else if let page = browser.active?.builtPage, page.window === window {
                window.makeFirstResponder(page)
            }
        }
        owner = nil
    }

    private func saveOptions() {
        options.save()
        sortWork?.cancel()
        newTabs.removeAll()
        for browser in BrowserWindows.shared.browsers {
            let panel = browser.recentPanel
            guard panel !== self, !panel.editing, panel.options != options else { continue }
            panel.sortWork?.cancel()
            panel.newTabs.removeAll()
            panel.options = options
            if panel.showing { panel.refresh() }
        }
    }

    func settings() {
        if editing {
            saveOptions()
            editing = false
            refresh()
        } else {
            lookup?.cancel()
            editing = true
        }
    }

    func hover(_ index: Int) {
        let p = NSEvent.mouseLocation
        guard hypot(p.x - atOpen.x, p.y - atOpen.y) > 2, rows.indices.contains(index) else { return }
        selection = index
    }

    /// Keep a local copy ahead of an identical URL in another space.
    /// A private tab can only switch to private tabs in the visible row.
    private func openTabs(in browser: Browser) -> [Tab] {
        var tabs = browser.tabs.filter {
            $0.shy == privateMode && !Switcher.agents($0) && !Agents.shared.sealed($0)
        }.sorted { ($0.id == browser.activeID ? .distantFuture : $0.touched) >
                   ($1.id == browser.activeID ? .distantFuture : $1.touched) }
        guard !privateMode, browser.spacesShown, !browser.blank else { return tabs }
        var ids = Set(tabs.map(\.id))
        var away: [Tab] = []
        for space in browser.spaces where space.id != browser.spaceID {
            for tab in browser.parked[space.id]?.tabs ?? [] {
                guard !tab.shy, !tab.bench, tab.guest == nil, !tab.isBlank,
                      !Agents.shared.sealed(tab), ids.insert(tab.id).inserted else { continue }
                away.append(tab)
            }
        }
        tabs += away.sorted { $0.touched > $1.touched }
        return tabs
    }

    func refresh(keeping index: Int? = nil) {
        guard showing, let browser = owner else { return }
        lookup?.cancel()
        search = RecentSearch(query, rules: options.rules)
        var found: [Row] = []
        var seen = Set<String>()
        for tab in openTabs(in: browser) {
            let link = tab.address?.absoluteString ?? ""
            guard search.accepts(tab.label, link) || (tab.title != tab.label && search.accepts(tab.title, link)),
                  link.isEmpty || seen.insert(link).inserted else { continue }
            found.append(Row(id: tab.id.uuidString, group: .tabs, title: tab.label, url: tab.address, tab: tab))
        }
        let nTabs = found.count
        if !privateMode {
            var count = 0
            func append(_ nodes: [Bookmark], inFolder: Bool) {
                for node in nodes {
                    if count >= 5 && !inFolder { break }
                    let link = node.url ?? ""
                    let matches = inFolder || search.accepts(node.title, link)
                    if let children = node.children, expanded.contains(node.id) {
                        append(children, inFolder: true)
                    } else if matches && (link.isEmpty || seen.insert(link).inserted) {
                        found.append(Row(id: node.id.uuidString, group: .bookmarks, title: node.title,
                                         url: node.url.flatMap { URL(string: $0) }, folder: node.children))
                        if !inFolder { count += 1 }
                    }
                    if !inFolder, let children = node.children, !expanded.contains(node.id), !search.text.isEmpty || search.scope != nil {
                        append(children, inFolder: false)
                    }
                }
            }
            append(browser.bookmarks.roots, inFolder: false)
        }
        rows = found
        let initial = query.isEmpty && nTabs > 1 ? 1 : 0
        selection = max(0, min(index ?? initial, found.count - 1))
        guard !privateMode else { return }
        let visits = browser.history.places
        let recent = browser.history.recent().filter { !seen.contains($0.url.absoluteString) && search.accepts($0.title, $0.url.absoluteString) }
        rows += recent.map { Row(id: "history/" + $0.key, group: .history, title: $0.title, url: $0.url) }
        let request = search, excluded = seen, start = found
        lookup = Task { [weak self] in
            if !request.text.isEmpty { try? await Task.sleep(for: .milliseconds(210)) }
            guard !Task.isCancelled else { return }
            let work = Task.detached(priority: .userInitiated) { request.history(visits, skipping: excluded, limit: 25) }
            let result = await withTaskCancellationHandler(operation: { await work.value }, onCancel: { work.cancel() })
            guard !Task.isCancelled, let self, self.showing else { return }
            let id = self.selected?.id
            var unique = excluded
            self.rows = start + result.compactMap { visit in
                guard unique.insert(visit.url).inserted, let url = URL(string: visit.url), Bookmark.keepable(url) else { return nil }
                return Row(id: "history/" + visit.key, group: .history, title: visit.title, url: url)
            }
            self.selection = self.rows.firstIndex { $0.id == id } ?? 0
        }
    }

    func pick(_ index: Int) {
        guard let browser = owner, rows.indices.contains(index), browser.privateBrowsing == privateMode else { return }
        let row = rows[index]
        if row.folder != nil, let id = UUID(uuidString: row.id) {
            expanded.insert(id)
            refresh(keeping: index)
            focus += 1
            return
        }
        // A bookmark or history entry may have matched an older title.
        // Resolve its exact URL again at selection time, before opening a copy.
        let tabs = openTabs(in: browser)
        let target = row.tab.flatMap { original in tabs.first { $0 === original } }
            ?? row.url.flatMap { url in tabs.first { $0.address == url } }
        if let tab = target, let space = browser.spaceHolding(tab) {
            dismiss(restore: tab.id == browser.activeID)
            if space == browser.spaceID { browser.select(tab) }
            else { browser.goToParked(tab.id, in: space) }
        } else if row.tab != nil {
            refresh()
        } else if let url = row.url, Bookmark.keepable(url) {
            dismiss(restore: false)
            browser.open(url, foreground: true)
        }
    }

    func close(_ index: Int, below: Bool = false) {
        guard let browser = owner, rows.indices.contains(index), let selected = rows[index].tab,
              browser.tabs.contains(where: { $0 === selected }) else { return }
        let victims = rows[index...(below ? rows.count - 1 : index)].compactMap(\.tab).filter { tab in
            browser.tabs.contains(where: { $0 === tab }) && !tab.onCall && (!below || Self.canClose(tab))
        }
        guard !victims.isEmpty else { return }
        browser.close(victims)
        refresh(keeping: index)
        focus += 1
    }

    static func canClose(_ tab: Tab) -> Bool {
        tab.pin == nil && !tab.kept && !tab.noisy && !tab.onCall && !tab.bench && tab.everywhere == nil
    }

    func copy() {
        guard let url = selected?.url else { return }
        let board = PageCopy.board
        board.clearContents()
        board.setString(url.absoluteString, forType: .string)
        feedback = "URL copied"
        notice?.cancel()
        notice = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { self?.feedback = "" }
        }
    }

    func moveToWindow() {
        guard let browser = owner else { return }
        let tabs = browser.tabs.filter { !$0.shy && !$0.bench && !$0.onCall && $0.everywhere == nil && browser.partner(of: $0) == nil }
        guard !privateMode, !tabs.isEmpty else { return }
        let active = browser.active
        dismiss(restore: false)
        let windows = BrowserWindows.shared
        let other = windows.newWindow(from: browser)
        for tab in tabs { _ = windows.move(tab, from: browser, to: other, announce: false, selecting: tab === active) }
        if other.active == nil, let first = other.tabs.first { other.select(first) }
    }

    func handle(_ event: NSEvent) -> Bool {
        if Keymap.shared.matches(event, .recentTabs) { if !event.isARepeat { dismiss() }; return true }
        let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if event.keyCode == 53 { if editing { settings() } else { dismiss() }; return true }
        if flags == .command && event.keyCode == 13 { dismiss(); return true }
        guard !editing else { return false }
        atOpen = NSEvent.mouseLocation
        if flags == .command && event.keyCode == 8 { copy(); return true }
        if flags == .option && event.keyCode == 45 { moveToWindow(); return true }
        if flags == .shift && [124, 125].contains(event.keyCode) {
            if !event.isARepeat { close(selection, below: event.keyCode == 125) }
            return true
        }
        guard flags.isEmpty else { return false }
        switch event.keyCode {
        case 36, 76: pick(selection)
        case 125, 126: selection = max(0, min(rows.count - 1, selection + (event.keyCode == 125 ? 1 : -1)))
        default: return false
        }
        return true
    }

    var sortWork: Task<Void, Never>?
    var newTabs = Set<UUID>()
}
