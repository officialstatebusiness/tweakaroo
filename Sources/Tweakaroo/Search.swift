import SwiftUI

// Search for settings (the field at the top of the left-hand list, ⌘F).
//
// One line per card of the panel, with the names of the rows inside it. The Mac settings (Dock,
// Finder, Windows & motion, Screenshots) and every list of choices (trail styles, skins, widget
// kinds…) are read from their own catalogues, so those can never fall out of step.
// When you add a card or a row to a tab, add its name here too; --selftest checks every tab is covered.

struct SearchHit: Identifiable {
    let id: Int
    let tab: Tab
    /// The card to scroll to; empty for the top of the tab.
    let card: String
    /// What was found.
    let title: String
    /// Where it is: "Tab › Card".
    var path: String { card.isEmpty || card == title ? tab.rawValue : tab.rawValue + " › " + card }
}

enum SettingsSearch {
    private struct Line {
        let tab: Tab, card: String, rows: [String]
        init(_ tab: Tab, _ card: String, _ rows: String = "") {
            self.tab = tab; self.card = card
            self.rows = rows.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        init(_ tab: Tab, _ card: String, _ rows: [String]) { self.tab = tab; self.card = card; self.rows = rows }
    }

    private static let cards: [Line] = [
        Line(.themes, "", "Themes; Pick a theme"),
        Line(.themes, "Theme colours", "Primary; Secondary; Skin"),
        Line(.themes, "Carry it into macOS", "Accent colour; Dark mode; Wallpaper in the theme colours"),
        Line(.cursor, "Pointer trail", "Size; Length"),
        Line(.cursor, "Click effect", "Size"),
        Line(.screen, "Screen edge glow", "Thickness; Speed"),
        Line(.screen, "Infinity mirror", "Repeat the edge light inwards; Gap between rings; Fade into the distance; Spiral"),
        Line(.screen, "Front window border", "Glowing border on the active window; Colours travel around the border; Thickness; Corner roundness; Outline"),
        Line(.screen, "Menu bar and Dock", "Tint the menu bar; Menu bar colours drift; Menu bar strength; Dock underglow; Underglow strength"),
        Line(.screen, "Whole-screen filters", "Colour wash; Wash strength; Scanlines; Vignette; Vignette strength"),
        Line(.desktop, "Live desktop", "Strength; Speed; Animated wallpaper"),
        Line(.desktop, "Taskbar", "Put the real Dock away"),
        Line(.desktop, "Still wallpaper", "Wallpaper in the theme colours; Generate; Put mine back"),
        Line(.apps, "When an app opens", "Launch animation; Preview"),
        Line(.apps, "When you switch apps", "Name tag under the menu bar; Preview"),
        Line(.apps, "When Tweakaroo starts", "Startup screen; Boot screen; Preview"),
        Line(.widgets, "Your widgets", "Widgets on the desktop; Starter set; Remove all; Show widgets over windows; Arrange; Keep widgets above windows; Widget skin"),
        Line(.widgets, "Dancing characters", "Dance party; Remove all characters"),
        Line(.widgets, "Tidy my desktop", "Turn the desktop into stash widgets; Hide the real desktop icons"),
        Line(.widgets, "Add a widget", "Form"),
        Line(.takeover, "Takeover", "Replace the stock desktop; Take over; Give it back"),
        Line(.takeover, "One piece at a time", "Taskbar; Put the Dock away; Auto-hide the menu bar; Hide desktop icons"),
        Line(.takeover, "How far this goes"),
        Line(.studio, "Templates", "Save this arrangement; Saved arrangements"),
        Line(.studio, "Screen tile", "Show another screen; Second monitor; Window"),
        Line(.studio, "Scenes", "Countdown; Title"),
        Line(.studio, "Stream frame", "Frame around the shot; Name tag; Blinking LIVE light; Frame a 9:16 column; Thickness"),
        Line(.studio, "Record", "Record the screen; Resolution; Frame rate; Format; Computer sound; Microphone; Show the pointer"),
        Line(.studio, "Infinity mirror recording", "Record as an infinity mirror; Reflection size; Brightness per reflection; Twist per reflection; Theme-coloured edge on each reflection"),
        Line(.studio, "Camera", "Camera on screen; Size; Zoom (crop); Move left / right; Move up / down; Mirror; Themed frame; Live distortion; Distortion amount; Background"),
        Line(.studio, "Chat", "Chat on screen; Arrange camera and chat; Chat from; Channel; Live stream link; API key; Server; Post a line yourself; Width; Height; Text size; Fold chat; Reconnect"),
        Line(.studio, "Chat filters", "Hide a person; Bring back; Hide words; Slow mode; Chat delay; Subscribers and moderators only; Show the stream's chat rules"),
        Line(.studio, "Live status", "Messages; Viewer count; Hide message; Hide person"),
        Line(.studio, "Going live"),
        Line(.kristal, "Kristal Command", "Your social accounts in one place; Accounts; Planner; Inbox"),
        Line(.editor, "Lumina video editor", "Edit video on a multi-lane timeline; Open Lumina"),
        Line(.editor, "Keys", "Keyboard shortcuts"),
        Line(.graphics, "Preset", "Quality; Low; Medium; High; Ultra"),
        Line(.graphics, "Video", "Frame rate cap; Effect resolution; Upscaling; Particle density"),
        Line(.graphics, "Game guard", "While a game or full-screen app is in front; Also treat these apps as games; Battery saver; Pause; Calm"),
        Line(.graphics, "Why there's no AI upscaling"),
        Line(.dock, "Spacers", "Add a gap between Dock icons"),
        Line(.system, "Tweakaroo's look", "Space office; Night shift; Classic dark; Appearance"),
        Line(.system, "Reshell", "Restart the Dock, Finder and menu bar"),
        Line(.system, "Safety", "Undo everything; Restore my Mac; Panic switch"),
        Line(.system, "Keyboard shortcuts", "Shortcuts; Keys"),
        Line(.system, "Tweakaroo's own footprint", "Memory Tweakaroo is using right now"),
        Line(.system, "Startup", "Open Tweakaroo when you log in"),
        Line(.system, "What this is")
    ]

    /// Lists of choices, read from where they are defined.
    private static func choices() -> [Line] {
        func names<T: Option>(_ type: T.Type) -> [String] { T.allCases.map(\.label).filter { $0 != "Off" } }
        return [
            Line(.themes, "", Theme.all.map(\.name)),
            Line(.themes, "Theme colours", names(Skin.self)),
            Line(.cursor, "Pointer trail", names(TrailStyle.self)),
            Line(.cursor, "Click effect", names(ClickStyle.self)),
            Line(.screen, "Screen edge glow", names(EdgeStyle.self)),
            Line(.desktop, "Live desktop", names(WallStyle.self)),
            Line(.desktop, "Taskbar", names(BarStyle.self)),
            Line(.apps, "When an app opens", names(LaunchStyle.self)),
            Line(.apps, "When Tweakaroo starts", names(BootStyle.self)),
            Line(.widgets, "Add a widget", WidgetKind.addable.map(\.title)),
            Line(.widgets, "Dancing characters", ChibiKind.allCases.map(\.name)),
            Line(.studio, "Scenes", SceneKind.allCases.map(\.rawValue)),
            Line(.studio, "Templates", StreamTemplate.allCases.map(\.rawValue))
        ]
    }

    private struct Entry { let tab: Tab; let card: String; let title: String; let words: String }

    private static let entries: [Entry] = {
        var out: [Entry] = []
        for line in cards + choices() {
            if !line.card.isEmpty, !out.contains(where: { $0.tab == line.tab && $0.title == line.card }) {
                out.append(Entry(tab: line.tab, card: line.card, title: line.card, words: (line.tab.rawValue + " " + line.card).lowercased()))
            }
            for row in line.rows {
                out.append(Entry(tab: line.tab, card: line.card, title: row, words: (row + " " + line.card + " " + line.tab.rawValue).lowercased()))
            }
        }
        for t in Tweak.all {
            out.append(Entry(tab: t.tab, card: t.section, title: t.title, words: (t.title + " " + t.detail + " " + t.section + " " + t.tab.rawValue).lowercased()))
        }
        for tab in Tab.allCases {
            out.append(Entry(tab: tab, card: "", title: tab.rawValue, words: (tab.rawValue + " " + tab.blurb).lowercased()))
        }
        return out
    }()

    /// Every word of the query must appear. Names that start with the query come first.
    static func find(_ query: String, limit: Int = 40) -> [SearchHit] {
        let words = query.lowercased().split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init)
        guard !words.isEmpty else { return [] }
        let whole = words.joined(separator: " ")
        var scored: [(Int, Int, Entry)] = []
        for (i, e) in entries.enumerated() where words.allSatisfy({ e.words.contains($0) }) {
            let title = e.title.lowercased()
            let score = title.hasPrefix(whole) ? 0 : (title.contains(whole) ? 1 : (words.allSatisfy { title.contains($0) } ? 2 : 3))
            scored.append((score, i, e))
        }
        scored.sort { ($0.0, $0.1) < ($1.0, $1.1) }
        var seen = Set<String>()
        var hits: [SearchHit] = []
        for (_, i, e) in scored {
            let key = e.tab.rawValue + "|" + e.card + "|" + e.title.lowercased()
            guard seen.insert(key).inserted else { continue }
            hits.append(SearchHit(id: i, tab: e.tab, card: e.card, title: e.title))
            if hits.count >= limit { break }
        }
        return hits
    }

    /// For the self-test: tabs with nothing to find, and how many entries there are.
    static func coverage() -> (entries: Int, emptyTabs: [Tab]) {
        (entries.count, Tab.allCases.filter { tab in !entries.contains { $0.tab == tab && !$0.card.isEmpty } })
    }
}
