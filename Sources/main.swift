import AppKit

// MARK: - Dates

private let cal = Calendar.current
private let fi = Locale(identifier: "fi_FI")

func stamp(_ date: Date) -> Int {
    let c = cal.dateComponents([.year, .month, .day], from: date)
    return c.year! * 10000 + c.month! * 100 + c.day!
}

func date(fromStamp s: Int) -> Date {
    var c = DateComponents()
    c.year = s / 10000; c.month = (s / 100) % 100; c.day = s % 100
    return cal.date(from: c) ?? Date()
}

/// "Maanantai 17.8."
func label(_ s: Int) -> String {
    let f = DateFormatter()
    f.locale = fi
    f.dateFormat = "EEEE d.M."
    return f.string(from: date(fromStamp: s)).capitalized(with: fi)
}

func heading(_ s: Int) -> String {
    let today = stamp(Date())
    if s == today { return "Tänään — \(label(s))" }
    if s == stamp(cal.date(byAdding: .day, value: 1, to: Date())!) { return "Huomenna — \(label(s))" }
    return label(s)
}

// MARK: - Diets

private let dietNames = [
    "G": "gluteeniton", "L": "laktoositon", "M": "maidoton", "VL": "vähälaktoosinen",
    "VEG": "vegaani", "VS": "vähemmän suolaa", "K": "kasvis", "A": "allergeeniton",
]

func dietTooltip(_ codes: [String]) -> String {
    codes.map { dietNames[$0.uppercased()] ?? $0 }.joined(separator: ", ")
}

// MARK: - App

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var status: NSStatusItem!
    private var source = Source.current
    private var data: MenuData?
    private var error: String?
    private var fetchedAt: Date?

    func applicationDidFinishLaunching(_: Notification) {
        NSApp.setActivationPolicy(.accessory)
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "fork.knife", accessibilityDescription: "Ruokalista")
        status.button?.image?.isTemplate = true
        let m = NSMenu()
        m.delegate = self
        status.menu = m
        if source == nil { pick() } else { fetch() }
    }

    // MARK: Data

    private func fetch(force: Bool = false) {
        guard let requested = source else { return }
        if !force, let t = fetchedAt, Date().timeIntervalSince(t) < 1800 { return }
        Fetcher.load(requested) { [weak self] result in
            guard let self, requested == self.source else { return }
            switch result {
            case let .success(d): data = d; error = nil; fetchedAt = Date()
            case let .failure(e): error = e.localizedDescription
            }
        }
    }

    private func select(_ new: Source) {
        source = new
        Source.current = new
        data = nil
        error = nil
        fetchedAt = nil
        fetch(force: true)
    }

    // MARK: Menu

    func menuWillOpen(_ m: NSMenu) {
        fetch()
        m.removeAllItems()
        m.addItem(header(data?.title ?? source?.title ?? "Ei ruokalistaa valittuna"))

        if source == nil {
            m.addItem(disabled("Valitse ruokalista alta"))
        } else if let error {
            m.addItem(disabled(error))
        } else if let data {
            let today = stamp(Date())
            let upcoming = data.days.filter { $0.stamp >= today }
            if upcoming.isEmpty { m.addItem(disabled("Ei tulevia ruokalistoja")) }
            // ponytail: today + tomorrow inline (the case you actually open this for),
            // the rest of the week behind submenus so the menu stays short.
            for (i, day) in upcoming.enumerated() {
                m.addItem(.separator())
                if i < 2 {
                    m.addItem(header(heading(day.stamp)))
                    for line in rows(for: day) { m.addItem(line) }
                } else {
                    let parent = NSMenuItem(title: heading(day.stamp), action: nil, keyEquivalent: "")
                    let sub = NSMenu()
                    for line in rows(for: day) { sub.addItem(line) }
                    parent.submenu = sub
                    m.addItem(parent)
                }
            }
        } else {
            m.addItem(disabled("Ladataan…"))
        }

        m.addItem(.separator())
        m.addItem(action("Vaihda ruokalista…", #selector(pick), key: ",", symbol: "list.bullet"))
        m.addItem(action("Avaa selaimessa", #selector(openWeb), key: "o", symbol: "safari"))
        m.addItem(action("Päivitä", #selector(refresh), key: "r", symbol: "arrow.clockwise"))
        m.addItem(action("Lopeta", #selector(quit), key: "q", symbol: "xmark.circle"))
    }

    private func rows(for day: DayMenu) -> [NSMenuItem] {
        let sections = day.sections.filter { !$0.dishes.isEmpty }
        guard !sections.isEmpty else { return [disabled("Ei ruokailua")] }
        var out: [NSMenuItem] = []
        for section in sections {
            // A single unnamed meal option is noise; only label when there are several.
            if sections.count > 1 { out.append(disabled(section.name.uppercased(), small: true)) }
            for dish in section.dishes {
                let mi = NSMenuItem(title: dish.name, action: nil, keyEquivalent: "")
                mi.attributedTitle = dishTitle(dish)
                mi.indentationLevel = sections.count > 1 ? 1 : 0
                if !dish.diets.isEmpty { mi.toolTip = dietTooltip(dish.diets) }
                mi.isEnabled = false
                out.append(mi)
            }
        }
        return out
    }

    /// Dish name in normal weight, metadata trailing in small grey type.
    private func dishTitle(_ dish: Dish) -> NSAttributedString {
        let s = NSMutableAttributedString(
            string: dish.name,
            attributes: [.font: NSFont.menuFont(ofSize: 0), .foregroundColor: NSColor.labelColor])
        var meta = dish.diets
        if let p = dish.portion, p > 0 { meta.append("\(p) g") }
        guard !meta.isEmpty else { return s }
        s.append(NSAttributedString(
            string: "   " + meta.joined(separator: " · "),
            attributes: [.font: NSFont.menuFont(ofSize: NSFont.smallSystemFontSize),
                         .foregroundColor: NSColor.secondaryLabelColor]))
        return s
    }

    private func header(_ text: String) -> NSMenuItem {
        let mi = NSMenuItem(title: text, action: nil, keyEquivalent: "")
        mi.attributedTitle = NSAttributedString(
            string: text,
            attributes: [.font: NSFontManager.shared.convert(NSFont.menuFont(ofSize: 0),
                                                             toHaveTrait: .boldFontMask)])
        mi.isEnabled = false
        return mi
    }

    private func disabled(_ text: String, small: Bool = false) -> NSMenuItem {
        let mi = NSMenuItem(title: text, action: nil, keyEquivalent: "")
        if small {
            mi.attributedTitle = NSAttributedString(
                string: text,
                attributes: [.font: NSFont.menuFont(ofSize: NSFont.smallSystemFontSize),
                             .foregroundColor: NSColor.secondaryLabelColor])
        }
        mi.isEnabled = false
        return mi
    }

    private func action(_ title: String, _ sel: Selector, key: String, symbol: String) -> NSMenuItem {
        let mi = NSMenuItem(title: title, action: sel, keyEquivalent: key)
        mi.target = self
        // Template images pick up the menu's own tint, so they dim with a disabled row.
        mi.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 13, weight: .regular))
        mi.image?.isTemplate = true
        return mi
    }

    @objc private func pick() {
        MainActor.assumeIsolated { PickerWindow.show { [weak self] source in self?.select(source) } }
    }
    @objc private func openWeb() { if let u = source?.webURL { NSWorkspace.shared.open(u) } }
    @objc private func refresh() { fetch(force: true) }
    @objc private func quit() { NSApp.terminate(nil) }
}

// ponytail: one assert-based check for the parsing that can silently go wrong.
// Run with `MacSchoolMenu --selftest`.
if CommandLine.arguments.contains("--selftest") {
    guard case let .jamix(c, k, mt, _)? = Source.parse(jamixLink:
        "https://fi.jamix.cloud/apps/menu/?anro=10000&k=1&mt=2") else { fatalError("link not parsed") }
    assert(c == "10000" && k == "1" && mt == 2)
    guard case let .jamix(_, _, mt2, _)? = Source.parse(jamixLink:
        "https://fi.jamix.cloud/apps/menu/?anro=1&k=2") else { fatalError("mt-less link not parsed") }
    assert(mt2 == nil)
    assert(Source.parse(jamixLink: "https://example.com/") == nil)
    assert(stampFromISO("2026-08-17") == 20260817)
    assert(stampFromISO("2026-08-17T10:00:00") == 20260817)
    assert(stampFromISO("nope") == nil)
    print("selftest ok")
    exit(0)
}

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.run()
