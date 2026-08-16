import AppKit
import SwiftUI

// MARK: - Directory payloads

private struct JKitchenRow: Decodable {
    struct MType: Decodable { let menuTypeId: Int; let menuTypeName: String }
    let kitchenId: Int
    let kitchenName: String
    let city: String?
    let menuTypes: [MType]?
}
private struct JCustomer: Decodable { let customerId: String; let kitchens: [JKitchenRow] }

private struct WProvider: Decodable, Identifiable {
    let id: String
    let name: String
    let category: String?
    let location: String?
    let endpoint: String
}
private struct WList: Decodable { let providers: [WProvider] }

/// One selectable row, flattened from either directory.
private struct Choice: Identifiable {
    let id: String
    let name: String
    let detail: String
    let source: Source
}

// MARK: - Window

@MainActor
final class PickerWindow {
    private static var window: NSWindow?

    static func show(onPick: @escaping (Source) -> Void) {
        if let w = window { w.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true); return }
        let view = PickerView { source in
            onPick(source)
            window?.close()
        }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 520),
                         styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = "Valitse ruokalista"
        w.contentView = NSHostingView(rootView: view)
        w.center()
        w.isReleasedWhenClosed = false
        window = w
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

// MARK: - View

private struct PickerView: View {
    enum Tab: String, CaseIterable { case jamix = "Jamix", wilma = "wilma-foodmenu" }

    let onPick: (Source) -> Void

    @State private var tab = Tab.jamix
    @State private var query = ""
    @State private var jamix: [Choice] = []
    @State private var wilma: [Choice] = []
    @State private var base = UserDefaults.standard.string(forKey: "wilmaBase") ?? "http://localhost:3000"
    @State private var link = ""
    @State private var status: String?

    var body: some View {
        VStack(spacing: 12) {
            Picker("", selection: $tab) {
                ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if tab == .wilma {
                HStack {
                    TextField("http://localhost:3000", text: $base)
                        .textFieldStyle(.roundedBorder)
                    Button("Hae", action: loadWilma)
                }
            }

            TextField("Etsi…", text: $query)
                .textFieldStyle(.roundedBorder)

            List(results) { choice in
                Button {
                    onPick(choice.source)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(choice.name)
                        Text(choice.detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .listStyle(.inset)

            if tab == .jamix {
                HStack {
                    TextField("Liitä Jamix-linkki (…/apps/menu/?anro=…&k=…&mt=…)", text: $link)
                        .textFieldStyle(.roundedBorder)
                    Button("Käytä") {
                        if let s = Source.parse(jamixLink: link) { onPick(s) }
                        else { status = "Linkistä ei löytynyt anro- ja k-parametreja" }
                    }
                    .disabled(link.isEmpty)
                }
            }

            if let status {
                Text(status).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(minWidth: 460, minHeight: 520)
        .task { loadJamix() }
    }

    private var results: [Choice] {
        let all = tab == .jamix ? jamix : wilma
        guard !query.isEmpty else { return all }
        let q = query.folding(options: .diacriticInsensitive, locale: .current).lowercased()
        return all.filter {
            ($0.name + " " + $0.detail)
                .folding(options: .diacriticInsensitive, locale: .current)
                .lowercased().contains(q)
        }
    }

    // MARK: Loading

    private func loadJamix() {
        guard jamix.isEmpty else { return }
        status = "Ladataan Jamix-keittiöitä…"
        let url = URL(string: "https://fi.jamix.cloud/apps/menuservice/rest/haku/public")!
        URLSession.shared.dataTask(with: url) { data, _, _ in
            let customers = data.flatMap { try? JSONDecoder().decode([JCustomer].self, from: $0) } ?? []
            // One row per menu type, because that is what the mt= parameter selects.
            let rows = customers.flatMap { c in
                c.kitchens.flatMap { k -> [Choice] in
                    let types = k.menuTypes ?? []
                    guard !types.isEmpty else {
                        return [Choice(id: "\(c.customerId)-\(k.kitchenId)", name: k.kitchenName,
                                       detail: k.city ?? "",
                                       source: .jamix(customer: c.customerId, kitchen: "\(k.kitchenId)",
                                                      menuType: nil, title: k.kitchenName))]
                    }
                    return types.map { t in
                        Choice(id: "\(c.customerId)-\(k.kitchenId)-\(t.menuTypeId)",
                               name: k.kitchenName,
                               detail: [k.city, t.menuTypeName].compactMap { $0 }.joined(separator: " · "),
                               source: .jamix(customer: c.customerId, kitchen: "\(k.kitchenId)",
                                              menuType: t.menuTypeId, title: k.kitchenName))
                    }
                }
            }
            DispatchQueue.main.async {
                jamix = rows
                status = rows.isEmpty ? "Jamix-hakemistoa ei saatu ladattua" : nil
            }
        }.resume()
    }

    private func loadWilma() {
        let trimmed = base.trimmingCharacters(in: CharacterSet(charactersIn: " /"))
        UserDefaults.standard.set(trimmed, forKey: "wilmaBase")
        guard let url = URL(string: trimmed + "/menus") else { status = "Kelvoton osoite"; return }
        status = "Ladataan palveluntarjoajia…"
        URLSession.shared.dataTask(with: url) { data, _, err in
            let providers = data.flatMap { try? JSONDecoder().decode(WList.self, from: $0) }?.providers ?? []
            DispatchQueue.main.async {
                wilma = providers.map {
                    Choice(id: $0.id, name: $0.name,
                           detail: [$0.category, $0.location].compactMap { $0 }.joined(separator: " · "),
                           source: .wilma(base: trimmed, path: $0.endpoint, title: $0.name))
                }
                status = providers.isEmpty
                    ? (err?.localizedDescription ?? "Ei palveluntarjoajia osoitteesta \(trimmed)/menus")
                    : nil
            }
        }.resume()
    }
}
