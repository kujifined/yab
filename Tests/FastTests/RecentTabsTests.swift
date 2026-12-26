import AppKit
import Testing
@testable import Fast

struct RecentTabsTests {
    @Test func detectsEitherKeyboardLayout() {
        #expect(RecentSearch("пшерги").matches("GitHub Issues"))
        #expect(RecentSearch("gjxnf").matches("Почта"))
        #expect(RecentSearch("  Git  ").matches("GitHub"))
        #expect(RecentSearch("архив").accepts("", "https://x.test/%D0%B0%D1%80%D1%85%D0%B8%D0%B2"))
    }

    @Test func prefixOnlyFiltersHostAndPath() {
        let rules = "gh github.com gist.example.org\nw https://example.com/Work/"
        let github = RecentSearch(" GH todos ", rules: rules)
        #expect(github.accepts("TODOS", "https://gist.example.org/1"))
        #expect(github.accepts("", "https://github.com/todos"))
        #expect(!github.accepts("todos", "https://foo.org/?redirect=github.com"))
        #expect(!github.accepts("feature", "https://github.com/issues"))
        #expect(RecentSearch("w", rules: rules).accepts("", "https://example.com/work/notes"))
        #expect(!RecentSearch("w", rules: rules).accepts("", "https://example.com/home"))
        #expect(RecentSearch("ghx", rules: rules).scope == nil)
    }

    @Test func historyRespectsOrderingExclusionsAndLimit() {
        var entries = [String: Visit]()
        for i in 0..<90 {
            let url = "https://test.example/\(i)"
            entries[url] = Visit(url: url, key: url, title: "Test", count: 1, last: Date(timeIntervalSince1970: Double(i)))
        }
        let result = RecentSearch("test").history(entries, skipping: ["https://test.example/89"], limit: 3)
        #expect(result.map(\.url) == [88, 87, 86].map { "https://test.example/\($0)" })
        #expect(RecentSearch("").history(entries, skipping: [], limit: 0).isEmpty)
    }

    @Test func automaticActionsAreOptIn() throws {
        let defaults = RecentOptions()
        #expect(!defaults.avoidDuplicates && !defaults.limitTabs && !defaults.reorder)
        var customized = defaults
        customized.rules = "gh github.com\nwork example.org"
        customized.excluded = "docs.example.org"
        customized.maximum = 32
        customized.limitTabs = true
        let encoded = try JSONEncoder().encode(customized)
        #expect(try JSONDecoder().decode(RecentOptions.self, from: encoded) == customized)
    }

    @MainActor @Test func protectedTabs() {
        _ = NSApplication.shared
        let tab = Tab(bench: true)
        #expect(!RecentTabsModel.canClose(tab))
        tab.adopt()
        #expect(RecentTabsModel.canClose(tab))
        tab.noisy = true
        #expect(!RecentTabsModel.canClose(tab))
        tab.noisy = false
        tab.kept = true
        #expect(!RecentTabsModel.canClose(tab))
        tab.kept = false
        tab.pin = "Q"
        #expect(!RecentTabsModel.canClose(tab))
    }

    @MainActor @Test func keyBelongsToBrowserInBothLayouts() {
        let cmdE = Hotkey("e", .command)
        let map = Keymap.resolveAll(chosen: ["extensions":""])
        #expect(map.actions[.recentTabs] == cmdE)
        #expect(map.actions[.callCamera] == cmdE)
        #expect(Shortcut.reservesPageKey(.recentTabs, readAs: cmdE))
        #expect(Command.recentTabs.shortcutAction == .recentTabs)
        #expect(Keymap.resolveAll(chosen: ["recentTabs":""]).actions[.recentTabs] == nil)
    }
}
