// TabBuddy/TabProviders/Plugins/DiaTabPlugin.swift
//
// Dia (company.thebrowser.dia) — dedicated plugin.
//
// Uses in-process NSAppleScript with direct per-tab iteration.
// Avoids `id of w` and `id of t` which may throw in Dia's scripting dictionary.
// Uses window index + tab index as identifiers instead.
import AppKit

struct DiaTabPlugin: TabProviderPlugin {
    let bundleIdentifier = "company.thebrowser.dia"
    let displayName = "Dia"

    func fetchTabs(for window: WindowInfo) async throws -> [TabInfo] {
        return await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                let tabs = Self.fetchViaDiaAppleScript(window: window)
                if !tabs.isEmpty {
                    cont.resume(returning: tabs)
                    return
                }
                print("[DiaTabPlugin] AppleScript returned empty, trying AX fallback")
                cont.resume(returning: fetchBrowserTabsViaAX(for: window))
            }
        }
    }

    // MARK: - AppleScript Tab Fetch

    static func fetchViaDiaAppleScript(window: WindowInfo) -> [TabInfo] {
        // Minimal script: only accesses name/title, URL — no `id of` calls.
        // Uses window index (wIdx) and tab index (tabIdx) as identifiers.
        let script = """
        tell application "Dia"
            set d to (ASCII character 9)
            set n to (ASCII character 10)
            set output to ""
            set wIdx to 1
            repeat with w in every window
                try
                    set wName to ""
                    try
                        set wName to title of w
                    end try
                    set tabIdx to 1
                    repeat with t in every tab of w
                        try
                            set tabTitle to ""
                            try
                                set tabTitle to name of t
                            on error
                                try
                                    set tabTitle to title of t
                                end try
                            end try
                            set tabURL to ""
                            try
                                set tabURL to URL of t
                            end try
                            if tabTitle is not "" then
                                set output to output & tabTitle & d & tabURL & d & tabIdx & d & wName & d & wIdx & n
                            end if
                        end try
                        set tabIdx to tabIdx + 1
                    end repeat
                end try
                set wIdx to wIdx + 1
            end repeat
            return output
        end tell
        """

        print("[DiaTabPlugin] Running AppleScript for Dia tabs...")
        let raw = runAppleScript(script)
        print("[DiaTabPlugin] AppleScript result: \(raw == nil ? "nil" : "\(raw!.count) chars")")

        guard let raw = raw, !raw.isEmpty else {
            print("[DiaTabPlugin] AppleScript returned nil or empty — will fall back to AX")
            return []
        }

        print("[DiaTabPlugin] First 300 chars: \(raw.prefix(300))")

        // Parse TSV: title \t url \t tabIdx \t windowTitle \t windowIdx
        var allTabs: [(title: String, url: String?, index: Int, windowTitle: String, windowIdx: String)] = []
        let lines = raw.components(separatedBy: "\n")
        for line in lines {
            let fields = line.components(separatedBy: "\t")
            guard fields.count >= 5 else { continue }
            let title = fields[0]
            let url   = fields[1].isEmpty || fields[1] == "missing value" ? nil : fields[1]
            let idx   = Int(fields[2]) ?? (allTabs.count + 1)
            guard !title.isEmpty else { continue }
            allTabs.append((title: title, url: url, index: idx,
                            windowTitle: fields[3], windowIdx: fields[4]))
        }

        print("[DiaTabPlugin] Parsed \(allTabs.count) tabs from \(Set(allTabs.map(\.windowIdx)).count) window(s)")

        // Match tabs to the requested window by title.
        let target = window.windowTitle
        var matched = allTabs.filter { $0.windowTitle == target }
        if matched.isEmpty {
            matched = allTabs.filter {
                target.contains($0.windowTitle) || $0.windowTitle.contains(target)
            }
        }
        if matched.isEmpty {
            let groups = Dictionary(grouping: allTabs, by: \.windowIdx)
            if groups.count == 1 { matched = allTabs }
        }
        if matched.isEmpty {
            print("[DiaTabPlugin] No window match for '\(target.prefix(60))', returning all tabs")
            matched = allTabs
        }

        print("[DiaTabPlugin] Returning \(matched.count) tabs for window '\(target.prefix(60))'")

        return matched.map { tab in
            TabInfo(
                id: "dia-w\(tab.windowIdx)-t\(tab.index)",
                title: tab.title,
                url: tab.url,
                index: tab.index,
                isActive: false,  // Can't reliably detect without id; first tab is usually active
                axElement: nil,
                spaceId: window.spaceId
            )
        }
    }
}
