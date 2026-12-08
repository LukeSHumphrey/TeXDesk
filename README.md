<p align="center">
  <img src="Icon/AppIcon-1024.png" width="140" alt="TeXDesk app icon">
  &nbsp;&nbsp;
  <img src="Icon/Marginalia-1024.png" width="140" alt="Marginalia app icon">
</p>

<h1 align="center">TeXDesk and Marginalia</h1>

<p align="center">
Two native macOS apps for writing a thesis or paper with LaTeX and Zotero.
</p>

- **TeXDesk** is a LaTeX editor that runs your local MacTeX installation. It has a LaTeX-aware spellchecker, a bibliography-style picker with previews, Zotero and Git integration, and themes.
- **Marginalia** is a reading and note-taking app for the papers in your Zotero library. You read a paper's PDF next to its Markdown note, and highlights become quotes in the note. It also keeps track of which papers you have read. See [Marginalia](#marginalia).

The two share a notes folder and reading progress. TeXDesk shows your notes on whichever paper you are citing, and can insert a highlight as a quotation with its citation.

![TeXDesk main window: file sidebar, LaTeX editor with a citation preview, PDF with SyncTeX highlight, and compile messages](docs/images/main-window.png)

## Interface

The images on this page are mockups drawn from the app's layout, theme colours and fonts. The app itself uses native macOS controls, so small details differ.

**Main window** (Midnight theme, above): project files or document outline on the left, the editor with syntax colouring, spelling marks and a citation hover card, the PDF with the SyncTeX position highlighted and the zoom bar, and compile messages underneath.

**Bibliography style picker** (⇧⌘Y): every installed BibTeX or biblatex style, previewed with your own references before you apply it.

![Bibliography style picker previewing apalike](docs/images/style-picker.png)

**Themes** (Settings → Appearance): twelve colour schemes, each with its own patterned background behind the PDF, shared by both apps. The image shows the first seven.

![Seven of the themes: Classic, Paper, Graph, Blueprint, Midnight, Solarized Light and Solarized Dark](docs/images/themes.png)

**Notes on the paper you're citing** (sidebar → Notes): with the cursor in `\cite{kipf2017}`, the sidebar shows your Marginalia note on that paper, and Insert Quote adds a highlight as a quotation with its page. Hovering over the citation shows the same note and reading progress.

![TeXDesk with the Notes tab showing highlights for kipf2017, a quotation inserted into the editor, and the citation hover card](docs/images/texdesk-notes.png)

**Marginalia** has its own screenshots in the [Marginalia](#marginalia) section.

## What you need

| Component | Needed for | Required? |
|---|---|---|
| macOS 13 (Ventura) or later | Running the apps | Yes |
| Xcode, or Apple's Command Line Tools | Building the apps; also provides `git` | Yes |
| MacTeX (TeX Live 2026 or later) | TeXDesk: compiling, SyncTeX, bibliography styles, word count, latexdiff | For TeXDesk |
| Zotero 7 or later + Better BibTeX | TeXDesk: citation picker, .bib export, opening cited PDFs. Marginalia: the whole library and reader | For Marginalia; optional for TeXDesk |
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

Either one provides `swift` (to build the apps) and `git`. Check with:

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

### 3. Build the apps

```
git clone https://github.com/LukeSHumphrey/TeXDesk.git
cd TeXDesk
bash build.sh               # TeXDesk
bash build.sh Marginalia    # Marginalia
```

Each command compiles one app (build files go to `~/Library/Caches/TeXDesk-build`), assembles `build/TeXDesk.app` or `build/Marginalia.app` with its icon, signs it for this Mac and opens it. Everything, including errors, is written to `build.log`. The first build takes a few minutes; later ones are faster.

Drag the apps from `build/` into **Applications** to install them. Rebuild with the same commands after changing the source.

You can also open the folder in Xcode (File → Open, choose `Package.swift`), pick the **TeXDesk** or **Marginalia** scheme and press ⌘R. That runs the app without an app bundle. Marginalia sets its own Dock icon in that case; TeXDesk shows a generic one. Xcode's console also shows messages from macOS about Shortcuts and a missing bundle identifier, which are harmless.

### 4. Zotero

Required for Marginalia, optional for TeXDesk.

1. Install **Zotero 7** or later from <https://www.zotero.org/download/>.
2. Install **Better BibTeX**: download the latest `.xpi` from <https://retorque.re/zotero-better-bibtex/installation/>, then in Zotero choose Tools → Plugins, then the gear menu → Install Plugin From File.
3. Zotero → Settings → Advanced → turn on **Allow other applications on this computer to communicate with Zotero**. Marginalia needs this to read your library. TeXDesk needs it only to export a single collection rather than the whole library.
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

## TeXDesk features

| Feature | How |
|---|---|
| Project files | File → Open Project Folder (⌘O). Right-click a `.tex` file → Set as Main File. |
| Several projects | Each project has its own window. Opening a folder from a window that already has a project opens a new window; File → New Window (⌥⌘N) opens an empty one. Windows reopen with their projects after a restart, if macOS is set to restore windows. |
| Saving | Saves automatically two seconds after you stop typing, and when you switch file, window or app (Settings → Editor → Save automatically). ⌘S saves at once and, if "Compile when saving" is on, compiles. |
| Panes | Drag the dividers between the editor, the PDF and the compile messages. Double-click a divider to reset it. The window can be made narrow enough to sit beside Marginalia on a laptop screen; hide the sidebar for more room. |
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
| Hover | Hover over maths to see it rendered. Hover over a citation for its title, authors, venue and year, whether you have notes on it and how far you have read it (from Marginalia), with Notes, Open PDF and Show in Zotero. Open PDF (also on the right-click menu as Open Paper) opens the paper in Marginalia with your note; without Marginalia it opens the PDF in your default viewer. |
| Paper notes | Sidebar → Notes shows your Marginalia note on the paper whose `\cite{}` the cursor was last in: its highlights, your notes and reading progress. Insert Quote puts a highlight at the cursor as ``` ``…'' \cite[p.~3]{key} ```. Create Note starts a note from the .bib entry. Open Note and Create Note open the note in Marginalia. |
| Planner | ⇧⌘P, or the calendar button, opens a window for planning the project. Set a submission date, and for each chapter (or section, in a document without chapters) a word target, a due date, a status (planned, drafting, revising, done) and to-dos. It shows each chapter's words against its target, the papers it cites with how many have Marginalia notes and how many you have read, and its `% TODO` and `% FIXME` comments, which open the line when clicked. Each compile records the day's word count for a chart of progress over time. The plan is saved as `texdesk-plan.json` in the project folder, so it goes with the project in Git and Overleaf. |
| Bibliography style | ⇧⌘Y. Lists every installed `.bst` (BibTeX) or `.bbx` (biblatex) style and previews it with your own references. "Use" writes it into the main file. |
| Citation checks | The issues panel lists citation keys missing from your .bib files and, optionally, unused .bib entries. LaTeX → Check Citations refreshes it. |
| Zotero citations | ⇧⌘C opens Zotero's citation picker and inserts e.g. `\cite{key}`. |
| Zotero .bib | LaTeX → Update .bib from Zotero, or automatic refresh before each compile (Settings → Zotero). |
| Find in project | ⇧⌘F: search and replace across all .tex files (optionally .bib and other text files), with regex, case and whole-word options. |
| Tables | ⌥⌘T: a grid editor that writes booktabs, grid-line or plain `tabular` code. With the cursor in an existing tabular, it loads and updates that table. |
| Git | The sidebar shows each file's status (M, A, ?, D) and the branch. ⌃⌘G opens Source Control: tick files, view diffs, commit, pull (fast-forward only), push, history. Can initialise a repository, add a remote and add a LaTeX `.gitignore`. |
| Compare PDF | Source Control → History → Compare PDF runs latexdiff against that commit and opens a PDF with changes marked. It writes `main-diff-<hash>.tex` and `.pdf` next to the main file. |
| Overleaf | Pull from and push to a linked Overleaf project (Source Control → Overleaf). Pull merges Overleaf's changes; conflicts are reported for you to resolve. |
| Themes | Settings → Appearance, or View → Theme: Classic, Paper, Graph, Blueprint, Midnight, Solarized Light and Dark, Gruvbox Dark and Light, Tokyo Night, Oxford and Crimson. Each sets the editor colours, sidebar, toolbar and panel tints, and a patterned backdrop behind the PDF; the pattern can be chosen separately. |

## Troubleshooting

- **Build fails:** the errors are at the end of `build.log`. "plugin for module 'SwiftUIMacros' not found" means an old copy of the source; the current code avoids SwiftUI macros. "disk I/O error" on `build.db` came from building inside a synced Documents folder; `build.sh` now builds in `~/Library/Caches`. Delete any old `.build` folder in the project.
- **"latexmk was not found":** MacTeX isn't installed, or `/Library/TeX/texbin` is missing. Reinstall MacTeX.
- **Old icon in the Dock or Finder:** macOS caches icons. Quit and reopen the app, or move it into Applications and open it from there.
- **"Couldn't reach Zotero":** start Zotero and check Better BibTeX is installed (Zotero → Tools → Plugins).
- **Grammar check unavailable:** the LanguageTool server isn't running. Run `brew services start languagetool`, or turn the feature off.
- **Overleaf refused the login:** regenerate the token in Overleaf and enter it again. The Git integration needs a premium plan.
- **A shortcut opens another app:** another app has claimed that key combination system-wide (some cloud-storage apps use ⌥⌘G, which is why Source Control uses ⌃⌘G).
- **Marginalia says "Can't read Zotero":** Zotero isn't running, or Settings → Advanced → **Allow other applications on this computer to communicate with Zotero** is off.
- **Marginalia can't find a paper's PDF:** the item has no PDF attachment in Zotero, or the file isn't on this Mac. Files kept in cloud storage need to be downloaded first.
- **Open Note or Open PDF opens another app instead of Marginalia:** TeXDesk first asks a running Marginalia, then looks for the installed app. Build it with `bash build.sh Marginalia`, move it to Applications and open it once so macOS knows where it is. Open PDF also falls back to your PDF viewer when Marginalia has no paper with that citation key; check that Zotero is running and the paper has the same key there.
- **TeXDesk's Notes tab shows no note:** both apps use the notes folder set in Marginalia's Settings. Check that the note's file name matches the citation key (for example `smith2020.md`).

## Notes and known limits

- Warnings are attributed to files by following TeX's `(file …)` nesting in the log, which is approximate in multi-file projects. Errors use `-file-line-error` and are exact.
- The style preview compiles a small test document. Styles that need a particular document class may not render there even though they work in your document.
- Grammar checking sees only the prose: maths and citations are replaced by a placeholder word, so some suggestions near markup will be false alarms.
- Autocomplete uses the standard macOS completion list, which shows citation keys but not titles; hover over a key for its details.
- Compiling a project runs its code. `latexmk` reads any `latexmkrc` file in the project folder, and those files can run arbitrary commands, just as when running `latexmk` in Terminal. Only compile projects you trust, including ones cloned from Git or Overleaf. TeX Live's default restricted `\write18` mode applies; TeXDesk does not turn on `-shell-escape`.
- Zotero integration relies on Better BibTeX's local endpoints (`/better-bibtex/cayw`, `/better-bibtex/export/…`, `/better-bibtex/json-rpc`). Listing collections uses Zotero 7's local API.

## Marginalia

Marginalia is for reading the papers in your Zotero library and keeping notes on them. It reads your library through Zotero and never changes it.

![Marginalia in the Tokyo Night theme: Zotero collections, the papers in a collection, tabs, a PDF with two highlights, and its note with the highlights as coloured quotes, notes, tags and a checklist](docs/images/marginalia-reader.png)

**Home** (Gruvbox Light theme) shows recently added papers with read tick boxes and reading progress, and your recent notes:

![Marginalia's Home page: reading counts, recently added papers with tick boxes and progress bars, and recent notes](docs/images/marginalia-home.png)

### Reading

- **Library:** your Zotero collections and their papers, newest first, with search by title, author, citation key or year.
- **Reader:** a paper's PDF opens next to its note.
- **Highlights:** select text and press ⇧⌘H, use the toolbar button, or right-click. Each highlight is added to the note as a quote with its page number, in the colour chosen in the toolbar. The PDF file is not changed: highlights are drawn from the grey `<!-- highlight … -->` line under each quote. Right-click a highlight and choose **Remove Highlight** to delete it, or delete its block from the note.
- **Page links:** clicking "p. 3" in a note jumps to that page.
- **Tabs:** clicking a paper opens it in a preview tab, which has an italic title and is replaced by the next paper you click. Editing its note, adding a highlight or double-clicking the tab keeps it open. Right-click a paper for **Open in New Tab**. ⌘W closes a tab; ⇧⌘] and ⇧⌘[ switch between tabs.

### Home and reading progress

**Home** is shown when no tab is in front. Get there with the house button at the start of the tab strip, by clicking the logo, or with ⇧⌘0.

- It lists your most recently added papers with a **Read** tick box and reading progress ("p. 12 of 30"), a few counts, and your recent notes.
- A paper ticks itself once you have reached 80% of its pages in the reader. Click the box to set it yourself; right-click the paper and choose **Tick Automatically** to undo that.
- Progress counts pages shown in Marginalia's reader only, from the time you start using it. Reading elsewhere, such as in Zotero's own reader, isn't seen.

### Notes

- **One note per paper:** a Markdown file named after the paper's Better BibTeX citation key, for example `smith2020.md`. Without Better BibTeX, notes are named after the Zotero item key.
- **Standalone notes:** ⌘N creates a note that isn't about one paper, such as a chapter plan.
- **Links:** `[[smith2020]]` links to a paper, and `[[Chapter 2 plan]]` to a standalone note. Typing `[[` suggests both. Clicking a link opens it in a new tab.
- **Linked from:** a bar under each note lists the notes that link to it.
- **All Notes** (sidebar, or ⇧⌘N) lists every note, most recently changed first, with full-text search and tag filters.
- **Tags:** write `#tag` in a note, or list them in its `tags: [...]` line. Typing `#` suggests tags you have used.
- **Deleting:** right-click a note in the list or its tab and choose **Move to Bin…**, or select it in the list and press ⌫. The file goes to the Bin, so you can restore it from Finder. Deleting a paper's note also removes its highlights, because they are stored in the note.

### The note editor

- **Formatted as you type:** Markdown is shown formatted, and its markup appears only on the line you are editing. Highlight quotes have a bar in their highlight colour.
- **Formatting bar:** buttons for each style above the note; hover over a button for its shortcut.

| Style | Key | Style | Key |
|---|---|---|---|
| Bold | ⌘B | Heading 1–3 | ⌘1–⌘3 (⌘0 removes) |
| Italic | ⌘I | Bulleted list | ⇧⌘8 |
| Strikethrough | ⇧⌘X | Numbered list | ⇧⌘7 |
| Inline code | ⌘E | Checklist | ⇧⌘9 |
| Link | ⌘K | Quote | ⇧⌘. |
| Paper link | ⌥⌘K | | |

- **Lists:** Return continues bullet, numbered, checkbox and quote lines; Return on an empty item ends the list. Tab and ⇧Tab indent list items. Click a checkbox to tick it.
- **Pairs:** brackets, backticks and `**` close automatically.

### Layout

| Change | Key |
|---|---|
| Collections and papers / papers only / library hidden | ⌥⌘1 / ⌥⌘2 / ⌥⌘0 |
| Papers list in its own column / below the collections / hidden | ⌥⌘5 / ⌥⌘6 / ⌥⌘P |
| Note beside the paper / below it / hide or show | ⌥⌘3 / ⌥⌘4 / ⌥⌘N |

These are also in the View menu, the toolbar and the control at the bottom of the sidebar. Drag the dividers to resize the panes; double-click one to reset it. With the library hidden, the window fits beside TeXDesk on a laptop screen.

Notes save a second after you stop typing, and when you switch to another app. Marginalia also opens Markdown files from Finder (Open With → Marginalia), notes from TeXDesk's Notes tab, and papers from TeXDesk's Open PDF; a paper's note opens with its PDF. Marginalia uses the same themes as TeXDesk (View → Theme, or Settings → Appearance); each app remembers its own choice.

### Where things are kept

| What | Where |
|---|---|
| Notes | `~/Documents/Research Notes`, or the folder chosen in Marginalia's Settings. Both apps use this folder. |
| Reading progress | `.marginalia-reading.json` in the notes folder |
| Settings | `io.github.lukeshumphrey.marginalia`; the notes folder setting is shared as `io.github.lukeshumphrey.scholar` |

## Contributing

Issues and pull requests are welcome. Both apps are in one Swift package (`Package.swift`):

- `Sources/TeXDesk`: the LaTeX editor.
- `Sources/Marginalia`: the reading and notes app.
- `Sources/ScholarCore`: code both use: Zotero access, the notes folder and its index, reading progress, themes, the resizable panes and the links between the two apps.

`bash build.sh` and `bash build.sh Marginalia` build them, and `build.log` has the output. Keep personal paths and build products out of commits: `.gitignore` already excludes `.build/`, `build/`, `build.log` and LaTeX auxiliary files.

## Licence

MIT. See [LICENSE](LICENSE).

## Uninstalling

- Delete `TeXDesk.app`, `Marginalia.app` and `~/Library/Caches/TeXDesk-build`.
- Remove the settings: `defaults delete io.github.lukeshumphrey.texdesk`, `defaults delete io.github.lukeshumphrey.marginalia` and `defaults delete io.github.lukeshumphrey.scholar`.
- Your notes folder is left alone; delete it yourself if you no longer want the notes.
- MacTeX: `sudo rm -rf /usr/local/texlive/2026 /Library/TeX`, plus the TeX apps in `/Applications/TeX`.
