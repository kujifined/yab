import SwiftUI

struct RecentTabsPanel: View {
    let browser: Browser
    @ObservedObject var model: RecentTabsModel
    @FocusState private var searching: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if model.showing {
            GeometryReader { proxy in
                ZStack {
                    Color.black.opacity(0.13).ignoresSafeArea()
                        .onTapGesture { model.dismiss() }
                    Group {
                        if model.editing {
                            RecentOptionsView(model: model)
                        } else {
                            results
                        }
                    }
                    .frame(width: min(580, max(180, proxy.size.width - 44)),
                           height: min(max(130, proxy.size.height - 70), model.editing ? 440 : 494))
                    .cardFrame(glass: browser.prefs.lookGlass)
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("Recent Tabs")
                    .onChange(of: model.focus) { focusSearch() }
                    .onChange(of: model.editing) { if !model.editing { focusSearch() } }
                    .onAppear { focusSearch() }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { note in
                if let window = note.object as? NSWindow, window === BrowserWindows.shared.window(for: browser) {
                    model.dismiss(restore: false)
                }
            }
            .onChange(of: browser.spaceID) { model.dismiss(restore: false) }
            .onChange(of: browser.privateBrowsing) { model.dismiss(restore: false) }
            .transition(reduceMotion ? .identity : .opacity)
        }
    }

    private func focusSearch() {
        DispatchQueue.main.async {
            if model.showing && !model.editing { searching = true }
        }
    }

    private var results: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").font(.system(size: 17, weight: .medium)).foregroundStyle(.secondary)
                TextField("Search tabs, bookmarks and history", text: $model.query)
                    .font(.system(size: 17))
                    .textFieldStyle(.plain)
                    .focusEffectDisabled()
                    .focused($searching)
                if !model.query.isEmpty {
                    Button { model.query = ""; focusSearch() } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.secondary).keyTip("Clear search")
                } else {
                    KeyGlyphs(keys: Keymap.shared.text(.recentTabs), size: 12)
                }
                Button { model.settings() } label: { Image(systemName: "gearshape").font(.system(size: 15)) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).keyTip("Recent Tabs settings")
            }
            .frame(height: 48).padding(.horizontal, 12)
            Divider()
            if let key = model.search.scope {
                HStack {
                    Text(key).fontWeight(.semibold).foregroundStyle(Color.accentColor)
                    Text(model.search.patterns.joined(separator: ", ")).lineLimit(1).foregroundStyle(.secondary)
                    Spacer()
                }.font(.caption).padding(.horizontal, 12).padding(.top, 8)
            }
            if model.rows.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: model.query.isEmpty ? "rectangle.stack" : "magnifyingglass")
                        .font(.system(size: 22))
                    Text(model.query.isEmpty ? "No recent tabs" : "No results").font(.headline)
                }.foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                list
            }
            if model.options.hints || !model.feedback.isEmpty {
                Divider()
                if !model.feedback.isEmpty {
                    Label(model.feedback, systemImage: "checkmark").font(.callout).frame(height: 32)
                } else {
                    ViewThatFits(in: .horizontal) {
                        hints(full: true)
                        hints(full: false)
                    }.padding(.horizontal, 12).frame(height: 32)
                }
            }
        }
    }

    private var list: some View {
        // Lazy rows may still render while the next history pass is replacing the list.
        let rows = model.rows
        let local = Set(browser.tabs.map(\.id))
        return ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, item in
                        if index == 0 || rows[index - 1].group != item.group {
                            Text(item.group.rawValue)
                                .font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                                .padding(.leading, 12).padding(.top, 10).padding(.bottom, 4)
                        }
                        RecentResult(item: item, current: item.tab?.id == browser.activeID && item.tab != nil,
                                     local: item.tab.map { local.contains($0.id) } ?? false,
                                     selected: index == model.selection,
                                     choose: { if let i = model.rows.firstIndex(where: { $0.id == item.id }) { model.pick(i) } },
                                     close: { if let i = model.rows.firstIndex(where: { $0.id == item.id }) { model.close(i) } })
                            .id(item.id)
                            .onHover { if $0 { model.hover(index) } }
                    }
                }
                .padding(.vertical, 4)
            }
            .onChange(of: model.selection) {
                if let id = model.selected?.id { reader.scrollTo(id) }
            }
            .onChange(of: model.query) {
                if let first = model.rows.first?.id { reader.scrollTo(first, anchor: .top) }
            }
        }
    }

    private func hints(full: Bool) -> some View {
        HStack(spacing: 8) {
            hint("↑↓", "Navigate")
            Spacer(minLength: 0)
            hint("⇧→", "Close")
            if full {
                Spacer(minLength: 0)
                hint("⇧↓", "Close below")
            }
            Spacer(minLength: 0)
            hint("⌘C", "Copy URL")
            if full && !browser.privateBrowsing {
                Spacer(minLength: 0)
                hint("⌥N", "Move tabs")
            }
        }
    }

    private func hint(_ key: String, _ label: String) -> some View {
        HStack(spacing: 6) {
            KeyGlyphs(keys: key, size: 11)
            Text(label).font(.system(size: 11)).foregroundStyle(.secondary)
        }.fixedSize()
    }
}

private struct RecentResult: View {
    let item: RecentTabsModel.Row
    let current: Bool
    let local: Bool
    let selected: Bool
    let choose: () -> Void
    let close: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            Button(action: choose) {
                HStack(spacing: 12) {
                    icon.frame(width: 22, height: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title.isEmpty ? item.host : item.title)
                            .font(.system(size: 13.5, weight: .medium)).lineLimit(1).truncationMode(.tail)
                        if !item.host.isEmpty {
                            Text(item.host).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 4)
                    if current { Text("Current").font(.caption).foregroundStyle(.secondary) }
                    if let tab = item.tab {
                        if tab.pin != nil || tab.kept { Image(systemName: "pin.fill").foregroundStyle(.secondary) }
                        if tab.noisy { Image(systemName: "speaker.wave.2.fill").foregroundStyle(.secondary) }
                    }
                    if item.folder != nil { Image(systemName: "chevron.right").foregroundStyle(.secondary) }
                    else if selected && !hovering { KeyGlyphs(keys: "↩", size: 13, tint: .accentColor) }
                }.frame(height: 48).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
            if hovering, local, let tab = item.tab, !tab.onCall {
                Button(action: close) { Image(systemName: "xmark").frame(width: 20, height: 24) }
                    .buttonStyle(.plain).keyTip("Close tab")
            }
        }
        .padding(.horizontal, 12)
        .background(selected ? Color.accentColor.opacity(0.15) : Color.clear,
                    in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
        .onHover { hovering = $0 }
    }

    @ViewBuilder private var icon: some View {
        if let image = item.tab?.icon ?? item.url.flatMap({ Favicons.shared.cached(page: $0) }) {
            Image(nsImage: image).resizable().scaledToFit().frame(width: 20, height: 20)
        } else {
            Image(systemName: item.folder != nil ? "folder.fill" : item.group == .history ? "clock" :
                    item.group == .bookmarks ? "bookmark" : "globe")
                .font(.system(size: 17)).foregroundStyle(item.folder != nil ? Color.accentColor : Color.secondary)
        }
    }
}
