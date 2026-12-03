<p align="center">
  <img src="Icon/AppIcon-1024.png" width="160" alt="TeXDesk app icon">
</p>

<h1 align="center">TeXDesk</h1>

<p align="center">
A native macOS LaTeX editor that runs your local MacTeX installation, with a LaTeX-aware spellchecker, a bibliography-style picker with previews, Zotero and Git integration, and themes.
</p>

![TeXDesk main window: file sidebar, LaTeX editor with a citation preview, PDF with SyncTeX highlight, and compile messages](docs/images/main-window.png)

## Interface

The images on this page are mockups drawn from the app's layout, theme colours and fonts. The app itself uses native macOS controls, so small details differ.

**Main window** (Midnight theme, above): project files or document outline on the left, the editor with syntax colouring, spelling marks and a citation hover card, the PDF with the SyncTeX position highlighted and the zoom bar, and compile messages underneath.

**Bibliography style picker** (⇧⌘Y): every installed BibTeX or biblatex style, previewed with your own references before you apply it.

![Bibliography style picker previewing apalike](docs/images/style-picker.png)

**Themes** (Settings → Appearance): seven colour schemes, each with its own patterned background behind the PDF.

![The seven themes: Classic, Paper, Graph, Blueprint, Midnight, Solarized Light and Solarized Dark](docs/images/themes.png)

## What you need

| Component | Needed for | Required? |
|---|---|---|
| macOS 13 (Ventura) or later | Running the app | Yes |
| Xcode, or Apple's Command Line Tools | Building the app; also provides `git` | Yes |
| MacTeX (TeX Live 2026 or later) | Compiling, SyncTeX, bibliography styles, word count, latexdiff | Yes |
| Zotero 7 + Better BibTeX | Citation picker, .bib export, opening cited PDFs | Optional |
| Homebrew + LanguageTool | Grammar and style checking | Optional |
| Overleaf premium plan (or institutional licence) | Syncing with Overleaf over Git | Optional |
| GnuPG | Lets `tlmgr` verify package signatures | Optional |

macOS already includes Perl, which `latexmk`, `latexdiff` and `texcount` need.

## Installation

### 1. Apple developer tools

Either install **Xcode** from the Mac App Store (about 3 GB to download), then in Terminal:

```
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
sudo xcodebuild -license accept
```

or install only the **Command Line Tools** (smaller):

```
xcode-select --install
```

Either one provides `swift` (to build TeXDesk) and `git`. Check with:

```
swift --version
git --version
```

### 2. MacTeX

1. Download `MacTeX.pkg` from <https://tug.org/mactex/> (about 6.4 GB; about 9 GB once installed) and open it.
2. It installs to `/usr/local/texlive/2026` and links the tools into `/Library/TeX/texbin`, which is where TeXDesk looks for them. Earlier TeX Live versions are left in place.
3. Check it is the active version:

   ```
   tex --version | head -1
   kpsewhich -var-value=TEXMFDIST
   ```

   The second line should end in `texlive/2026/texmf-dist`.
4. Update packages to the latest releases:

   ```
   sudo tlmgr update --self --all
   ```

   If this fails with "could not get texlive.tlpdb", the randomly chosen mirror didn't respond. Run it again, or pin a mirror near you from <https://ctan.org/mirrors>:

   ```
   sudo tlmgr option repository https://<mirror-host>/<path>/systems/texlive/tlnet
   sudo tlmgr update --all
   ```

   **TeX Live Utility** (in `/Applications/TeX`) does the same with a button.
5. Optional: remove an older TeX Live once the new one works, e.g. `sudo rm -rf /usr/local/texlive/2024`. This is permanent.

TeXDesk uses these MacTeX tools: `latexmk`, `pdflatex`/`xelatex`/`lualatex`, `bibtex`, `biber`, `synctex`, `kpsewhich`, `texcount` and `latexdiff`. The full MacTeX includes all of them. With **BasicTeX** instead, add the missing ones:

```
sudo tlmgr install latexmk biber biblatex texcount latexdiff standalone preview varwidth natbib booktabs
```

Keep TeX Live current with `sudo tlmgr update --self --all` every month or two. A new MacTeX installer is only needed once a year.

### 3. Build TeXDesk

```
git clone https://github.com/LukeSHumphrey/TeXDesk.git
cd TeXDesk
bash build.sh
```

This compiles the app (build files go to `~/Library/Caches/TeXDesk-build`), assembles `build/TeXDesk.app` with its icon, signs it for this Mac and opens it. Everything, including errors, is written to `build.log`. The first build takes a few minutes; later ones are faster.

Drag `build/TeXDesk.app` into **Applications** to install it. Rebuild with the same command after changing the source.

You can also open the folder in Xcode (File → Open, choose `Package.swift`) and press ⌘R. That runs the app without an app bundle, so the Dock shows a generic icon.

### 4. Zotero (optional)

1. Install **Zotero 7** from <https://www.zotero.org/download/>.
2. Install **Better BibTeX**: download the latest `.xpi` from <https://retorque.re/zotero-better-bibtex/installation/>, then in Zotero choose Tools → Plugins, then the gear menu → Install Plugin From File.
3. To pick a single collection to export (rather than the whole library): Zotero → Settings → Advanced → turn on **Allow other applications on this computer to communicate with Zotero**.
4. In TeXDesk: Settings → Zotero sets the .bib file name, the collection, BibTeX or BibLaTeX format, and whether to refresh the .bib before each compile.

Zotero must be running for citations, exports and "Open PDF" to work. Everything goes through Zotero's local server on `127.0.0.1:23119`; nothing is sent over the internet.

### 5. Grammar checking (optional)

Needs Homebrew (<https://brew.sh>). LanguageTool runs as a background Java service on your Mac:

```
brew install languagetool
brew services start languagetool
```

Then turn on Settings → Editor → **Grammar and style checking**. The server address defaults to `http://localhost:8081`. To remove it:

```
brew services stop languagetool
brew uninstall languagetool
```

### 6. Overleaf sync (optional)

Overleaf's Git integration is a premium feature (individual plan, group plan or institutional licence).

1. In Overleaf: Account Settings → Git integration → **Generate token**.
2. In TeXDesk, either File → New Project → **Clone from Overleaf** (paste the project link and the token), or for an existing project, Source Control → **Overleaf** → paste the link and token → Link.

The token is given to Git's credential helper, which stores it in the macOS Keychain. TeXDesk keeps no copy. Overleaf's branch is `master`; TeXDesk pushes your current branch to it.

### 7. Git identity (once)

Committing needs a name and email:

```
git config --global user.name "Your Name"
git config --global user.email "you@example.com"
```

Pushing to GitHub or another host uses whatever already works in Terminal (Keychain or an SSH key).

## Features

| Feature | How |
|---|---|
| Project files | File → Open Project Folder (⌘O). Right-click a `.tex` file → Set as Main File. |
| New project | File → New Project (⇧⌘N): article, thesis (one file per chapter, biblatex), Beamer talk, letter or empty; or clone from Overleaf. |
| Compile | ⌘B. Runs `latexmk` with the engine chosen in the toolbar (pdflatex, xelatex, lualatex). BibTeX or biber runs automatically. |
| Source → PDF | ⌘J highlights the cursor position in the PDF (SyncTeX). |
| PDF → source | ⌘-click in the PDF. |
| Errors | Listed under the editor; click one to jump to the line. "Raw Log" shows the full latexmk output. |
| Spelling | The macOS spellchecker on prose only (commands, maths, comments, labels, citation keys and URLs are skipped). Right-click a word for suggestions, Learn or Ignore. Language in the toolbar. |
| Grammar | Optional LanguageTool checking (blue dotted underline; right-click for suggestions). See Installation step 5. |
| Autocomplete | `\` plus two letters suggests commands. Inside `\cite{`, `\ref{`, `\begin{`, `\input{` and `\includegraphics{` it suggests .bib keys, labels, environments and project files. Typing the `}` of `\begin{env}` adds the matching `\end{env}`. |
| Outline | Sidebar → Outline: parts, chapters, sections, figures and tables, following `\input` and `\include`. Click to jump. |
| Word count | The toolbar shows the total after each compile. Click it for body text, headings, captions and a per-section breakdown (texcount). |
| Hover | Hover over maths to see it rendered. Hover over a citation for its title, authors, venue and year, with Open PDF and Show in Zotero. |
| Bibliography style | ⇧⌘Y. Lists every installed `.bst` (BibTeX) or `.bbx` (biblatex) style and previews it with your own references. "Use" writes it into the main file. |
| Citation checks | The issues panel lists citation keys missing from your .bib files and, optionally, unused .bib entries. LaTeX → Check Citations refreshes it. |
| Zotero citations | ⇧⌘C opens Zotero's citation picker and inserts e.g. `\cite{key}`. |
| Zotero .bib | LaTeX → Update .bib from Zotero, or automatic refresh before each compile (Settings → Zotero). |
| Find in project | ⇧⌘F: search and replace across all .tex files (optionally .bib and other text files), with regex, case and whole-word options. |
| Tables | ⌥⌘T: a grid editor that writes booktabs, grid-line or plain `tabular` code. With the cursor in an existing tabular, it loads and updates that table. |
| Git | The sidebar shows each file's status (M, A, ?, D) and the branch. ⌃⌘G opens Source Control: tick files, view diffs, commit, pull (fast-forward only), push, history. Can initialise a repository, add a remote and add a LaTeX `.gitignore`. |
| Compare PDF | Source Control → History → Compare PDF runs latexdiff against that commit and opens a PDF with changes marked. It writes `main-diff-<hash>.tex` and `.pdf` next to the main file. |
| Overleaf | Pull from and push to a linked Overleaf project (Source Control → Overleaf). Pull merges Overleaf's changes; conflicts are reported for you to resolve. |
| Themes | Settings → Appearance, or View → Theme: Classic, Paper, Graph, Blueprint, Midnight, Solarized Light and Dark. Each sets the editor colours, sidebar, toolbar and panel tints, and a patterned backdrop behind the PDF; the pattern can be chosen separately. |

## Troubleshooting

- **Build fails:** the errors are at the end of `build.log`. "plugin for module 'SwiftUIMacros' not found" means an old copy of the source; the current code avoids SwiftUI macros. "disk I/O error" on `build.db` came from building inside a synced Documents folder; `build.sh` now builds in `~/Library/Caches`. Delete any old `.build` folder in the project.
- **"latexmk was not found":** MacTeX isn't installed, or `/Library/TeX/texbin` is missing. Reinstall MacTeX.
- **Old icon in the Dock or Finder:** macOS caches icons. Quit and reopen the app, or move it into Applications and open it from there.
- **"Couldn't reach Zotero":** start Zotero and check Better BibTeX is installed (Zotero → Tools → Plugins).
- **Grammar check unavailable:** the LanguageTool server isn't running. Run `brew services start languagetool`, or turn the feature off.
- **Overleaf refused the login:** regenerate the token in Overleaf and enter it again. The Git integration needs a premium plan.
- **A shortcut opens another app:** another app has claimed that key combination system-wide (some cloud-storage apps use ⌥⌘G, which is why Source Control uses ⌃⌘G).

## Notes and known limits

- Warnings are attributed to files by following TeX's `(file …)` nesting in the log, which is approximate in multi-file projects. Errors use `-file-line-error` and are exact.
- The style preview compiles a small test document. Styles that need a particular document class may not render there even though they work in your document.
- Grammar checking sees only the prose: maths and citations are replaced by a placeholder word, so some suggestions near markup will be false alarms.
- Autocomplete uses the standard macOS completion list, which shows citation keys but not titles; hover over a key for its details.
- Zotero integration relies on Better BibTeX's local endpoints (`/better-bibtex/cayw`, `/better-bibtex/export/…`, `/better-bibtex/json-rpc`). Listing collections uses Zotero 7's local API.

## Contributing

Issues and pull requests are welcome. The app is a Swift package (`Package.swift`, sources in `Sources/TeXDesk`); `bash build.sh` builds it and `build.log` has the output. Keep personal paths and build products out of commits: `.gitignore` already excludes `.build/`, `build/`, `build.log` and LaTeX auxiliary files.

## Licence

MIT. See [LICENSE](LICENSE).

## Uninstalling

- Delete `TeXDesk.app` and `~/Library/Caches/TeXDesk-build`.
- Settings are stored under the bundle ID `io.github.lukeshumphrey.texdesk`: `defaults delete io.github.lukeshumphrey.texdesk`.
- MacTeX: `sudo rm -rf /usr/local/texlive/2026 /Library/TeX`, plus the TeX apps in `/Applications/TeX`.
