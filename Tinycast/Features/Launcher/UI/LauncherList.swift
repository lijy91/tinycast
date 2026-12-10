import SwiftUI

struct LauncherList: View {

    @Environment(\.metrics) private var metrics
    let results: [AppEntry]
    /// The flat row id the screen has selected, not an entry id: a fallback can repeat a result.
    let selectedRowID: String?
    let favorites: [FavoritesStore.Item]
    let meetingCount: Int
    let suggestionCount: Int
    let matchCount: Int
    /// Changes only when the list should scroll, so mouse selection never yanks it.
    let scroll: ScrollIntent
    /// The card at flat index 0, when one leads. At most one ever does.
    var card: LeadCard?
    var cardSelected = false
    var onActivateCard: () -> Void = {}
    var onCardActions: () -> Void = {}
    let onActivate: (AppEntry) -> Void
    let onActions: (AppEntry) -> Void
    let onActivateFavorite: (Int) -> Void
    let onFavoriteActions: (Int) -> Void
    let onDropped: () -> Void
    var files: FileSection?
    /// The `Use "…" with` section, always last; nil when nothing is typed.
    var fallbacks: FallbackSection?
    @Environment(RunningAppsMonitor.self) private var runningApps

    /// What the fallback section draws and where its rows go, addressed by position.
    struct FallbackSection {
        let title: String
        let entries: [AppEntry]
        let onActivate: (Int) -> Void
        let onActions: (Int) -> Void
        let onConfigure: () -> Void
    }

    struct FileSection {
        let results: [FileSearchResult]
        let onActivate: (Int) -> Void
        let onActions: (Int) -> Void
    }

    /// Calc answers a typed query and the card an empty one, so only one ever leads.
    enum LeadCard: Equatable {
        case calc(CalcResult)
        case meeting(MeetingEvent, now: Date)
        case color(ColorValue)

        var sectionTitle: String {
            switch self {
            case .calc: return String(localized: "Calculator")
            case .meeting: return String(localized: "Meeting")
            case .color: return String(localized: "Color")
            }
        }

        var rowID: String {
            switch self {
            case .calc: return "calc-card"
            case .meeting: return "meeting-card"
            case .color: return "color-card"
            }
        }
    }

    private enum Row: Identifiable {
        case header(String)
        /// Its own case, because only this header carries a gear.
        case fallbackHeader(String)
        case card(LeadCard)
        case app(AppEntry, flatIndex: Int)
        case favorite(FavoritesStore.Item, index: Int, flatIndex: Int)
        case file(FileSearchResult, index: Int, flatIndex: Int)
        case fallback(AppEntry, index: Int, flatIndex: Int)
        var id: String {
            switch self {
            case .header(let title): return "header-" + title
            case .fallbackHeader: return "fallback-header"
            case .card(let card): return card.rowID
            case .app(let app, _): return app.id
            case .favorite(let favorite, _, _): return favorite.id
            case .file(let result, _, _): return "file-" + result.id
            case .fallback(let app, _, _): return "fallback-" + app.id
            }
        }
    }

    private var firstRowSelected: Bool {
        if card != nil { return cardSelected }
        return selectedRowID != nil && selectedRowID == (favorites.first?.id ?? results.first?.id)
    }

    private var rows: [Row] {
        var rows: [Row] = []
        var nextIndex = 0
        if let card {
            rows = [.header(card.sectionTitle), .card(card)]
            nextIndex = 1
        }
        let meetings = results.prefix(meetingCount)
        let suggestions = results.dropFirst(meetingCount).prefix(suggestionCount)
        let pinnedCount = meetingCount + suggestionCount
        let matches = results.dropFirst(pinnedCount).prefix(matchCount)
        let rest = results.dropFirst(pinnedCount + matchCount)
        var grouped: [AppEntry.Kind: [AppEntry]] = [:]
        for app in rest { grouped[app.kind, default: []].append(app) }
        func appendApps(_ apps: some Sequence<AppEntry>) {
            for app in apps {
                rows.append(.app(app, flatIndex: nextIndex))
                nextIndex += 1
            }
        }
        if !favorites.isEmpty {
            rows.append(.header(String(localized: "Favorites")))
            for (index, favorite) in favorites.enumerated() {
                rows.append(.favorite(favorite, index: index, flatIndex: nextIndex))
                nextIndex += 1
            }
        }
        if !meetings.isEmpty {
            rows.append(.header(AppEntry.Kind.meeting.descriptor.sectionTitle.resolved()))
            appendApps(meetings)
        }
        if !suggestions.isEmpty {
            rows.append(.header(String(localized: "Suggestions")))
            appendApps(suggestions)
        }
        if !matches.isEmpty {
            rows.append(.header(String(localized: "Results")))
            appendApps(matches)
        }
        // Publication order, so rows match the flat index.
        let kinds: [AppEntry.Kind] = [
            .meeting, .application, .systemSettings, .extensionCommand, .quicklink, .appleShortcut,
            .snippet, .systemAction, .windowLayout, .windowRoom, .windowCommand, .customCommand,
            .quickAction, .command
        ]
        for kind in kinds {
            guard let group = grouped[kind], !group.isEmpty else { continue }
            rows.append(.header(kind.descriptor.sectionTitle.resolved()))
            appendApps(group)
        }
        // A missing kind would make every later row activate its neighbour: assert instead.
        assert(
            grouped.keys.allSatisfy(kinds.contains),
            "kind missing from the launcher's section order: "
                + grouped.keys.filter { !kinds.contains($0) }.map(\.rawValue).joined(separator: ", "))
        if let files {
            rows.append(.header(String(localized: "Files")))
            for (index, result) in files.results.enumerated() {
                rows.append(.file(result, index: index, flatIndex: nextIndex))
                nextIndex += 1
            }
        }
        if let fallbacks {
            rows.append(.fallbackHeader(fallbacks.title))
            for (index, entry) in fallbacks.entries.enumerated() {
                rows.append(.fallback(entry, index: index, flatIndex: nextIndex))
                nextIndex += 1
            }
        }
        return rows
    }

    var body: some View {
        let rows = rows
        return Group {
            if results.isEmpty && favorites.isEmpty && card == nil && files == nil && fallbacks == nil {
                EmptyResults(text: String(localized: "No apps found"))
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(rows) { row in
                                switch row {
                                case .header(let title):
                                    SectionHeader(title: title, isFirst: row.id == rows.first?.id)
                                        .equatable()
                                case .fallbackHeader(let title):
                                    SectionHeader(
                                        title: title, isFirst: row.id == rows.first?.id,
                                        configure: fallbacks?.onConfigure,
                                        configureHelp: String(localized: "Configure Fallbacks…"))
                                case .card(let card):
                                    LeadCardView(card: card, selected: cardSelected)
                                        .contentShape(Rectangle())
                                        .onTapGesture(perform: onActivateCard)
                                        .onRightClick(perform: onCardActions)
                                        .padding(.bottom, metrics.spacing.xs)
                                        .selectionFrame(cardSelected)
                                case .app(let app, let flatIndex):
                                    AppRow(
                                        app: app,
                                        selected: app.id == selectedRowID,
                                        running: runningApps.isRunning(app),
                                        slot: nil,
                                        flatIndex: flatIndex,
                                        drag: drag(for: app),
                                        onActivate: { onActivate(app) },
                                        onActions: { onActions(app) }
                                    )
                                    .equatable()
                                case .favorite(let favorite, let index, let flatIndex):
                                    favoriteRow(favorite, index: index, flatIndex: flatIndex)
                                case .file(let result, let index, let flatIndex):
                                    LauncherFileRow(
                                        result: result,
                                        selected: row.id == selectedRowID,
                                        slot: nil,
                                        flatIndex: flatIndex,
                                        drag: result.rowDrag(dropped: onDropped),
                                        onActivate: { files?.onActivate(index) },
                                        onActions: { files?.onActions(index) }
                                    )
                                    .equatable()
                                case .fallback(let app, let index, let flatIndex):
                                    AppRow(
                                        app: app,
                                        selected: row.id == selectedRowID,
                                        running: false,
                                        slot: nil,
                                        flatIndex: flatIndex,
                                        drag: nil,
                                        onActivate: { fallbacks?.onActivate(index) },
                                        onActions: { fallbacks?.onActions(index) }
                                    )
                                    .equatable()
                                }
                            }
                        }
                        .padding(.horizontal, metrics.spacing.md)
                        .padding(.top, metrics.spacing.xs)
                        .padding(.bottom, metrics.spacing.md)
                        .hideNativeScrollers()
                        .scrollOriginAnchor()
                    }
                    .edgeDissolve()
                    .thinScrollbar()
                    // Snap to the origin on the first row so its header shows too.
                    .scrollFollowsSelection(
                        scroll, row: selectedRowID, atOrigin: firstRowSelected, proxy: proxy)
                }
            }
        }
    }

    @ViewBuilder
    private func favoriteRow(_ favorite: FavoritesStore.Item, index: Int, flatIndex: Int) -> some View {
        let slot = FavoriteSlots.digit(at: index)
        switch favorite {
        case .entry(let entry):
            AppRow(
                app: entry,
                selected: favorite.id == selectedRowID,
                running: runningApps.isRunning(entry),
                slot: slot,
                flatIndex: flatIndex,
                drag: drag(for: entry),
                onActivate: { onActivateFavorite(index) },
                onActions: { onFavoriteActions(index) }
            )
            .equatable()
        case .file(let file):
            LauncherFileRow(
                result: file,
                selected: favorite.id == selectedRowID,
                slot: slot,
                flatIndex: flatIndex,
                drag: file.rowDrag(dropped: onDropped),
                onActivate: { onActivateFavorite(index) },
                onActions: { onFavoriteActions(index) }
            )
            .equatable()
        }
    }

    /// Cache-only icon: the row holds its own smaller bitmap, and a decode would stall the drag.
    private func drag(for app: AppEntry) -> RowDrag? {
        guard app.canDragOut else { return nil }
        return RowDrag(
            item: { .file(app.url, image: IconCache.cached(app.iconSource, fileURL: app.url)) },
            dropped: onDropped)
    }
}

/// Draws whichever card leads; each feature still owns how its own card looks.
private struct LeadCardView: View {
    let card: LauncherList.LeadCard
    let selected: Bool

    var body: some View {
        switch card {
        case .calc(let result):
            CalculatorCard(result: result, selected: selected)
        case .meeting(let meeting, let now):
            MeetingCard(meeting: meeting, now: now, selected: selected)
        case .color(let color):
            ColorCard(color: color, selected: selected)
        }
    }
}

private struct LauncherFileRow: View, Equatable {
    let result: FileSearchResult
    let selected: Bool
    let slot: Character?
    let flatIndex: Int
    let drag: RowDrag
    let onActivate: () -> Void
    let onActions: () -> Void

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.result == rhs.result && lhs.selected == rhs.selected
            && lhs.slot == rhs.slot && lhs.flatIndex == rhs.flatIndex
    }

    var body: some View {
        FileSearchRow(result: result, selected: selected, showsLocation: true, slot: slot)
            .equatable()
            .contentShape(Rectangle())
            .onRowTap(drag: drag, perform: onActivate)
            .onRightClick(perform: onActions)
            .selectionFrame(selected)
    }
}

private struct AppRow: View, Equatable {

    @Environment(\.metrics) private var metrics
    let app: AppEntry
    let selected: Bool
    let running: Bool
    /// This row's ⌘-digit, or nil for a row no chord launches.
    let slot: Character?
    let flatIndex: Int
    private let hasDrag: Bool
    let drag: RowDrag?
    let onActivate: () -> Void
    let onActions: () -> Void
    /// Observed so a hotkey set/cleared in Settings re-renders the row's keycaps immediately.
    @Environment(HotKeyManager.self) private var hotKeys
    /// Observed for the same reason: an alias edit re-renders the row's badge at once.
    @Environment(AliasStore.self) private var aliases
    /// Observed here rather than up in the list, so a ⌘ press re-renders rows and not the palette.
    @Environment(PaletteState.self) private var palette
    @State private var hovered = false

    init(
        app: AppEntry, selected: Bool, running: Bool, slot: Character?, flatIndex: Int,
        drag: RowDrag?, onActivate: @escaping () -> Void, onActions: @escaping () -> Void
    ) {
        self.app = app
        self.selected = selected
        self.running = running
        self.slot = slot
        self.flatIndex = flatIndex
        self.hasDrag = drag != nil
        self.drag = drag
        self.onActivate = onActivate
        self.onActions = onActions
    }

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.app == rhs.app && lhs.selected == rhs.selected && lhs.running == rhs.running
            && lhs.slot == rhs.slot && lhs.flatIndex == rhs.flatIndex
            && lhs.hasDrag == rhs.hasDrag
    }

    /// Selection wins over hover when a row is both; otherwise hover shows its fainter layer.
    private var fill: Color {
        if selected { return Theme.Colors.selection }
        if hovered { return Theme.Colors.rowHover }
        return .clear
    }

    private var shortcutCaps: [String]? {
        guard let action = app.hotKeyAction else { return nil }
        return hotKeys.binding(for: action)?.keycaps
    }

    var body: some View {
        HStack(spacing: metrics.spacing.lg) {
            AppIconView(app: app, pointSize: metrics.size.resultRowIcon)
                .frame(width: metrics.size.resultRowIcon, height: metrics.size.resultRowIcon)
                .overlay(alignment: .bottom) {
                    if running {
                        Circle()
                            .fill(.secondary)
                            .frame(width: 3, height: 3)
                            .offset(y: 3)
                    }
                }
            if app.kind == .meeting {
                MeetingEntryContent(entryID: app.id) { meeting, _ in
                    CalendarBar(color: meeting.calendarColor)
                }
            }
            Text(app.name)
                .font(metrics.typography.rowTitle)
                .lineLimit(1)
            if let subtitle = app.subtitle {
                Text(subtitle)
                    .font(metrics.typography.rowTrailing)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            if let alias = aliases.alias(for: app.preferenceKey) {
                Text(alias)
                    .font(metrics.typography.rowTrailing)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, metrics.spacing.sm)
                    .padding(.vertical, metrics.spacing.xxs)
                    .background(
                        RoundedRectangle(cornerRadius: metrics.radius.menu, style: .continuous)
                            .fill(Theme.Colors.controlSurface))
            }
            if let caps = shortcutCaps {
                HStack(spacing: metrics.spacing.xxs) {
                    ForEach(Array(caps.enumerated()), id: \.offset) { _, cap in
                        KeyCapChip(text: cap, style: .outline)
                    }
                }
            }
            Spacer()
            if let refresh = app.backgroundRefresh {
                ExtensionRefreshIndicator(state: refresh)
                    .font(metrics.typography.rowTrailing)
            }
            if let slot, palette.commandHeld {
                HStack(spacing: metrics.spacing.xxs) {
                    KeyCapChip(text: "⌘", style: .outline)
                    KeyCapChip(text: String(slot), style: .outline)
                }
            } else if app.kind == .meeting {
                MeetingEntryContent(entryID: app.id) { MeetingTiming(meeting: $0, now: $1) }
            } else {
                Text(app.kindLabel)
                    .font(metrics.typography.rowTrailing)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, metrics.spacing.md)
        .padding(.vertical, metrics.spacing.sm)
        .background(
            RoundedRectangle(cornerRadius: metrics.radius.row, style: .continuous)
                .fill(fill)
        )
        .armedHover($hovered)
        .contentShape(Rectangle())
        .onRowTap(drag: drag, perform: onActivate)
        .onRightClick(perform: onActions)
        .selectionFrame(selected)
    }
}
