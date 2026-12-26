import SwiftUI

/// The optional rules only run for ordinary tabs, never for a restored window,
/// a task's tabs, private pages or the two sides of a split.
extension RecentTabsModel {
    func inserted(in browser: Browser, previous: [Tab]) {
        guard options.avoidDuplicates || options.limitTabs, !previous.isEmpty,
              browser.tabs.count == previous.count + 1 else { return }
        let known = Set(previous.map(\.id))
        if let tab = browser.tabs.first(where: { !known.contains($0.id) }),
           !tab.shy, !tab.bench, !tab.asleep, tab.pin == nil, !tab.kept {
            newTabs.formIntersection(browser.tabs.map(\.id))
            newTabs.insert(tab.id)
        }
    }

    private func eligible(_ tab: Tab, in browser: Browser) -> Bool {
        guard Self.canClose(tab), !tab.shy, tab.nest == nil, !tab.typing, browser.partner(of: tab) == nil,
              let url = tab.address, Bookmark.keepable(url) else { return false }
        let address = url.absoluteString.lowercased()
        return !options.excluded.lowercased().split(whereSeparator: \.isWhitespace).contains { address.contains($0) }
    }

    func loaded(_ tab: Tab, in browser: Browser) {
        guard newTabs.remove(tab.id) != nil else { return }
        Task { @MainActor [weak self, weak browser, weak tab] in
            guard let self, let browser, let tab, browser.tabs.contains(where: { $0 === tab }),
                  eligible(tab, in: browser) else { return }
            if options.avoidDuplicates, let other = browser.tabs.first(where: {
                $0 !== tab && $0.address == tab.address && !$0.shy && !$0.bench
            }) {
                if options.closeOlder {
                    if eligible(other, in: browser) { browser.close(other) }
                } else {
                    if browser.active === tab { browser.select(other) }
                    browser.close(tab)
                }
            }
            if options.limitTabs {
                let plain = browser.tabs.filter { !$0.shy && !$0.bench }
                let excess = plain.count - max(1, options.maximum)
                guard excess > 0 else { return }
                let oldest = plain.filter { $0 !== browser.active && $0 !== tab && self.eligible($0, in: browser) }
                    .sorted { $0.touched < $1.touched }
                browser.close(Array(oldest.prefix(excess)))
            }
        }
    }

    func activated(in browser: Browser) {
        sortWork?.cancel()
        guard options.reorder, !browser.privateBrowsing, let selected = browser.activeID else { return }
        sortWork = Task { [weak self, weak browser] in
            try? await Task.sleep(for: .milliseconds(self?.options.delay ?? 500))
            guard !Task.isCancelled, let self, let browser, options.reorder,
                  browser.activeID == selected, !showing, browser.pairs.isEmpty else { return }
            let loose = browser.tabs.filter { $0.pin == nil }
            let movable = loose.filter { !$0.kept && $0.nest == nil && !$0.bench && !$0.shy }
            let ids = Set(movable.map(\.id))
            var sorted = movable.sorted { a, b in
                let l = a.id == selected ? Date.distantFuture : a.touched
                let r = b.id == selected ? Date.distantFuture : b.touched
                return self.options.reverse ? l < r : l > r
            }.makeIterator()
            let order = loose.map { ids.contains($0.id) ? (sorted.next()?.id ?? $0.id) : $0.id }
            if order != loose.map(\.id) { browser.arrange(loose: order) }
        }
    }
}

struct RecentOptionsView: View {
    @ObservedObject var model: RecentTabsModel

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Recent Tabs").font(.headline)
                Spacer()
                Button("Done") { model.settings() }.buttonStyle(.yab(.primary))
            }.padding(12)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Toggle("Show keyboard shortcuts", isOn: $model.options.hints)
                    Divider()
                    Text("Search shortcuts").font(.headline)
                    TextField("gh github.com\nwork example.org docs.example.org", text: $model.options.rules, axis: .vertical)
                        .lineLimit(3...6)
                    Divider()
                    Toggle("Sort loose tabs by last use", isOn: $model.options.reorder)
                    if model.options.reorder {
                        HStack {
                            Toggle("Oldest first", isOn: $model.options.reverse)
                            Spacer()
                            Stepper("Delay  \(model.options.delay) ms", value: $model.options.delay, in: 0...5000, step: 100)
                        }
                    }
                    Toggle("Close duplicate tabs when opening a page", isOn: $model.options.avoidDuplicates)
                    if model.options.avoidDuplicates {
                        Toggle("Close the older tab", isOn: $model.options.closeOlder).padding(.leading, 20)
                    }
                    Toggle("Close the oldest tabs above a limit", isOn: $model.options.limitTabs)
                    if model.options.limitTabs {
                        Stepper("Maximum tabs  \(model.options.maximum)", value: $model.options.maximum, in: 1...500)
                    }
                    if model.options.limitTabs || model.options.avoidDuplicates {
                        TextField("Websites to exclude", text: $model.options.excluded, axis: .vertical)
                            .lineLimit(2...5)
                    }
                }
                .toggleStyle(.checkbox)
                .textFieldStyle(.roundedBorder)
                .padding(16)
            }
        }
    }
}
