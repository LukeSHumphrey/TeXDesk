import SwiftUI
import ScholarCore

struct SettingsView: View {
    var body: some View {
        TabView {
            EditorSettings().tabItem { Label("Editor", systemImage: "pencil") }
            AppearanceSettings().tabItem { Label("Appearance", systemImage: "paintpalette") }
            ZoteroSettings().tabItem { Label("Zotero", systemImage: "books.vertical") }
        }
        .frame(width: 520)
        .padding()
    }
}

private struct EditorSettings: View {
    @AppStorage("engine") private var engine = Engine.pdflatex.rawValue
    @AppStorage("compileOnSave") private var compileOnSave = false
    @AppStorage("autosave") private var autosave = true
    @AppStorage("editorFontSize") private var fontSize = 13.0
    @AppStorage("spellEnabled") private var spellEnabled = true
    @AppStorage("spellLanguage") private var spellLanguage = "en_GB"
    @AppStorage("autoComplete") private var autoComplete = true
    @AppStorage("autoCloseEnvironments") private var autoClose = true
    @AppStorage("hoverPreview") private var hoverPreview = true
    @AppStorage("grammarEnabled") private var grammarEnabled = false
    @AppStorage("grammarServer") private var grammarServer = "http://localhost:8081"

    var body: some View {
        Form {
            Picker("TeX engine", selection: $engine) {
                ForEach(Engine.allCases) { Text($0.rawValue).tag($0.rawValue) }
            }
            Toggle("Save automatically", isOn: $autosave)
            Text("Saves two seconds after you stop typing, and when you switch file, window or app.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Toggle("Compile when saving (⌘S)", isOn: $compileOnSave)
            Stepper("Editor font size: \(Int(fontSize))", value: $fontSize, in: 9...28)
            Toggle("Check spelling (prose only)", isOn: $spellEnabled)
            Picker("Spelling language", selection: $spellLanguage) {
                ForEach(NSSpellChecker.shared.availableLanguages, id: \.self) { code in
                    Text(Locale.current.localizedString(forIdentifier: code) ?? code).tag(code)
                }
            }
            Text("Words you choose “Learn” for are added to the macOS user dictionary, so other Mac apps share them.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Divider()
            Toggle("Suggest commands, citation keys, labels and files while typing", isOn: $autoComplete)
            Toggle("Add \\end{…} after typing \\begin{…}", isOn: $autoClose)
            Toggle("Preview maths and citations on hover", isOn: $hoverPreview)
            Divider()
            Toggle("Grammar and style checking (LanguageTool)", isOn: $grammarEnabled)
            TextField("LanguageTool server", text: $grammarServer)
                .disabled(!grammarEnabled)
            Text("Runs on your Mac: install with `brew install languagetool`, then `brew services start languagetool` (it listens on http://localhost:8081). Only the prose is sent, with LaTeX markup removed.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding()
    }
}

private struct ZoteroSettings: View {
    @AppStorage("zoteroBibFile") private var bibFile = "references.bib"
    @AppStorage("zoteroSource") private var source = "library"
    @AppStorage("zoteroFormat") private var format = "auto"
    @AppStorage("zoteroAutoRefresh") private var autoRefresh = false
    @AppStorage("citeCommandBibtex") private var citeBibtex = "cite"
    @AppStorage("citeCommandBiblatex") private var citeBiblatex = "autocite"

    @ViewState private var collections: [Zotero.Collection] = []
    @ViewState private var status = ""
    @ViewState private var zoteroReady: Bool? = nil

    var body: some View {
        Form {
            Section {
                HStack {
                    Circle()
                        .fill(zoteroReady == true ? Color.green : (zoteroReady == false ? Color.red : Color.gray))
                        .frame(width: 8, height: 8)
                    Text(zoteroReady == true ? "Zotero + Better BibTeX connected"
                         : zoteroReady == false ? "Zotero not reachable — start Zotero and install Better BibTeX"
                         : "Checking…")
                    Spacer()
                    Button("Check") { check() }
                }
            }
            Section("Citations") {
                Picker("BibTeX/natbib command", selection: $citeBibtex) {
                    ForEach(["cite", "citep", "citet", "citeauthor"], id: \.self) { Text("\\" + $0).tag($0) }
                }
                Picker("biblatex command", selection: $citeBiblatex) {
                    ForEach(["autocite", "parencite", "textcite", "cite", "footcite"], id: \.self) { Text("\\" + $0).tag($0) }
                }
            }
            Section("Bibliography file") {
                TextField("File name (in the main file's folder)", text: $bibFile)
                Picker("Export", selection: $source) {
                    Text("Whole library").tag("library")
                    ForEach(collections) { c in Text(c.name).tag(c.key) }
                    if source != "library" && !collections.contains(where: { $0.key == source }) {
                        Text(source).tag(source)
                    }
                }
                HStack {
                    Button("Load Collections") { loadCollections() }
                    Text(status).font(.caption).foregroundStyle(.secondary)
                }
                Picker("Format", selection: $format) {
                    Text("Match document (BibTeX or biblatex)").tag("auto")
                    Text("BibTeX").tag("bibtex")
                    Text("BibLaTeX").tag("biblatex")
                }
                Toggle("Update the .bib from Zotero before each compile", isOn: $autoRefresh)
            }
        }
        .padding()
        .onAppear { check() }
    }

    private func check() {
        zoteroReady = nil
        Zotero.probe { zoteroReady = $0 }
    }

    private func loadCollections() {
        status = "Loading…"
        Zotero.collections { result in
            switch result {
            case .success(let list):
                collections = list
                status = "\(list.count) collections"
            case .failure(let e):
                status = e.localizedDescription
            }
        }
    }
}
