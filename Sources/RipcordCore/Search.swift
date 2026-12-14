import Foundation

/// Commands Ripcord runs itself, listed alongside apps.
public enum BuiltinCommand: CaseIterable, Sendable {
  case clipboardHistory, searchSnippets, createSnippet, exportSnippets, importSnippets
  case settings, store
  case createQuicklink, searchQuicklinks, importQuicklinks, exportQuicklinks
  case searchEmoji
  case searchScriptCommands
  case ripcordNotes, createNote, searchNotes
  case runningApplications
  case searchFiles
  case resetWindowPosition, checkForUpdates, quit

  public var title: String {
    switch self {
    case .clipboardHistory: "Clipboard History"
    case .searchSnippets: "Search Snippets"
    case .createSnippet: "Create Snippet"
    case .exportSnippets: "Export Snippets"
    case .importSnippets: "Import Snippets"
    case .settings: "Ripcord Settings"
    case .store: "Store"
    case .createQuicklink: "Create Quicklink"
    case .searchQuicklinks: "Search Quicklinks"
    case .importQuicklinks: "Import Quicklinks"
    case .exportQuicklinks: "Export Quicklinks"
    case .searchEmoji: "Search Emoji & Symbols"
    case .searchScriptCommands: "Search Script Commands"
    case .ripcordNotes: "Ripcord Notes"
    case .createNote: "Create Note"
    case .searchNotes: "Search Notes"
    case .runningApplications: "Running Applications"
    case .searchFiles: "Search Files"
    case .resetWindowPosition: "Reset Ripcord Window Position"
    case .checkForUpdates: "Check for Updates"
    case .quit: "Quit Ripcord"
    }
  }

  /// What its row says it belongs to.
  public var group: String {
    switch self {
    case .createQuicklink, .searchQuicklinks, .importQuicklinks, .exportQuicklinks: "Quicklinks"
    case .searchEmoji: "Emoji & Symbols"
    case .searchScriptCommands: "Script Commands"
    case .ripcordNotes, .createNote, .searchNotes: "Notes"
    case .runningApplications: "System Actions"
    // Raycast's extension's name.
    case .searchFiles: "File Search"
    default: "Ripcord"
    }
  }

  /// The key its settings are stored under. Spelled out so renaming a case never strands them.
  public var settingsKey: String {
    switch self {
    case .clipboardHistory: "command:clipboard-history"
    case .searchSnippets: "command:search-snippets"
    case .createSnippet: "command:create-snippet"
    case .exportSnippets: "command:export-snippets"
    case .importSnippets: "command:import-snippets"
    case .settings: "command:settings"
    case .store: "command:store"
    case .createQuicklink: "command:create-quicklink"
    case .searchQuicklinks: "command:search-quicklinks"
    case .importQuicklinks: "command:import-quicklinks"
    case .exportQuicklinks: "command:export-quicklinks"
    case .searchEmoji: "command:search-emoji"
    case .searchScriptCommands: "command:search-script-commands"
    case .ripcordNotes: "command:ripcord-notes"
    case .createNote: "command:create-note"
    case .searchNotes: "command:search-notes"
    case .runningApplications: "command:running-applications"
    case .searchFiles: "command:search-files"
    case .resetWindowPosition: "command:reset-window-position"
    case .checkForUpdates: "command:check-for-updates"
    case .quit: "command:quit"
    }
  }

  /// The menu behind the footer's left button, in Raycast's place for app-level commands.
  public static let rootMenu = [
    MenuAction(
      title: "Settings", symbol: "gearshape", shortcut: "⌘,", action: .run(.settings)),
    MenuAction(
      title: "Check for Updates…", symbol: "arrow.clockwise", shortcut: "",
      action: .run(.checkForUpdates)),
    MenuAction(title: "Quit Ripcord", symbol: "power", shortcut: "⌘Q", action: .run(.quit)),
  ]
}

/// One row of an actions menu, with its shortcut written the way macOS menus show it.
public struct MenuAction: Equatable, Sendable {
  public let title: String
  /// An SF Symbols name.
  public let symbol: String
  /// Modifiers in ⌃⌥⇧⌘ order, then the key, e.g. "⇧⌘C"; "↵" for the primary action.
  public let shortcut: String
  public let action: SearchResult.Action
  /// Drawn in red, as Raycast draws Delete Alias.
  public let isDestructive: Bool
  /// A line above it, setting it apart from the items before.
  public let startsSection: Bool

  public init(
    title: String, symbol: String, shortcut: String, action: SearchResult.Action,
    isDestructive: Bool = false, startsSection: Bool = false
  ) {
    self.title = title
    self.symbol = symbol
    self.shortcut = shortcut
    self.action = action
    self.isDestructive = isDestructive
    self.startsSection = startsSection
  }

  /// Raycast's Disable Command, last and red, which turns the item with this key off.
  public static func disable(_ settingsKey: String) -> MenuAction {
    MenuAction(
      title: "Disable Command", symbol: "eye.slash", shortcut: "⌃⇧⌘D",
      action: .disableCommand(settingsKey), isDestructive: true, startsSection: true)
  }

  /// Raycast's Configure Command…, which opens `configureMenu` for the command with this key.
  public static func configure(_ settingsKey: String) -> MenuAction {
    MenuAction(
      title: "Configure Command…", symbol: "gearshape", shortcut: "⇧⌘,",
      action: .configureMenu(settingsKey))
  }

  /// What Configure Command… lists for the command with this settings key, given its settings:
  /// its settings page, then setting its hotkey and alias, then deleting those it has.
  public static func configureMenu(_ settingsKey: String, settings: ItemSettings?) -> [MenuAction] {
    let hasHotkey = settings?.hotkey != nil
    let hasAlias = !(settings?.alias ?? "").isEmpty
    let deletes: [(title: String, action: SearchResult.Action)] =
      (hasHotkey ? [("Delete Hotkey", .deleteHotkey(settingsKey))] : [])
      + (hasAlias ? [("Delete Alias", .deleteAlias(settingsKey))] : [])
    return [
      MenuAction(
        title: "Open Command Settings", symbol: "gearshape", shortcut: "",
        action: .configure(settingsKey)),
      MenuAction(
        title: hasHotkey ? "Update Hotkey…" : "Set Hotkey…", symbol: "keyboard", shortcut: "",
        action: .setHotkey(settingsKey), startsSection: true),
      MenuAction(
        title: hasAlias ? "Update Alias…" : "Set Alias…", symbol: "text.cursor",
        shortcut: "", action: .setAlias(settingsKey)),
    ]
      + deletes.enumerated().map { index, delete in
        MenuAction(
          title: delete.title, symbol: "trash", shortcut: "", action: delete.action,
          isDestructive: true, startsSection: index == 0)
      }
  }

}

public struct SearchResult: Identifiable, Equatable, Sendable {
  public enum Action: Equatable, Sendable {
    case open(URL)
    case copy(String)
    case reveal(URL)
    /// Opens Search Files with this typed after its name or alias at the root.
    case searchFiles(String)
    /// Opens Search Snippets with this typed, when nothing else matched it.
    case searchSnippets(String)
    /// Finder's Get Info window for the file, as its Show Info service opens it.
    case showInfo(URL)
    /// Pastes this text into the app in front, as Calculator's Paste Answer does.
    case pasteText(String)
    /// Puts this text in the search field in place of the query.
    case setQuery(String)
    case run(BuiltinCommand)
    case clip(UUID, ClipAction)
    /// The snippet at this index in the config.
    case snippet(Int, SnippetAction)
    /// `confirmed` once its warning has been answered, or for one with none.
    case system(SystemAction, confirmed: Bool = false)
    case window(WindowLayout)
    /// A folder or link opened in a chosen app, as an extension's row asks.
    case openWith(URL, app: URL)
    /// An extension row's `run` action, for the command with this settings key whose list is
    /// open; `confirmed` once its question has been answered, or for one with none.
    case extensionRun(String, ExtensionList.Action, confirmed: Bool = false)
    /// Settings, at the page that lists the command with this settings key.
    case configure(String)
    /// The Configure Command submenu of the command with this settings key.
    case configureMenu(String)
    /// The panel's own editor for the command's hotkey or alias, as Raycast's.
    case setHotkey(String)
    case setAlias(String)
    case deleteHotkey(String)
    case deleteAlias(String)
    /// Turns the app, command or Quicklink with this key off, as the On box in Settings does.
    case disableCommand(String)
    /// Hides, quits, force quits or restarts the running app with this settings key.
    case controlApp(String, AppControl)
    /// Reset Ranking: the item with this key leaves Suggestions until it's opened again.
    case resetRanking(String)
    /// A menu of these items in the ⌘K card's place, as Raycast's Copy as… opens one.
    indirect case submenu(title: String, items: [MenuAction])
    /// Create Snippet's form filled with this text, as Raycast's Save as Snippet; Esc goes back.
    case saveAsSnippet(String)
    /// Sets the output volume to this percent.
    case setVolume(Int)
    /// Opens Create Quicklink's form on the Quicklink at `index`, if it's still named `name`.
    case editQuicklink(index: Int, name: String)
    /// Deletes the Quicklink at `index`, if it's still named `name`: asked first, then done.
    case deleteQuicklink(index: Int, name: String, confirmed: Bool)
    /// Create Quicklink's form filled with a copy of the Quicklink at `index`, if it's still named
    /// `name`: " Copy" after its name, and no keyword, as Duplicate Snippet does.
    case duplicateQuicklink(index: Int, name: String)
    /// Deletes every Quicklink: always asked first, then done.
    case deleteAllQuicklinks(confirmed: Bool)
    /// An emoji as shown (in the skin tone picked), and as listed, for Frequently Used.
    case emoji(String, base: String, EmojiAction)
    /// Swaps the ⌘K menu for this emoji's skin tones, each pasted or copied as `EmojiAction`.
    case emojiSkinToneMenu(String, EmojiAction)
    /// Pins this emoji (without a tone) above Frequently Used, or unpins it.
    case togglePinnedEmoji(String)
    /// Takes this emoji (without a tone) out of Frequently Used.
    case resetEmojiRanking(String)
    /// Adds the item with this key to Favorites, or takes it out.
    case toggleFavorite(String)
    /// Runs the Script Command at this path.
    case runScript(String)
    /// Opens the extension command with this settings key.
    case openExtension(String)
    /// A `run` command's second way, on ⌘Return.
    case extensionAlternate(String)
    /// Starts the `background` command with this settings key, as a row's action asks.
    case startBackground(String, arguments: [String: String])
    /// Stops the `background` command with this settings key, from the row pinned while it runs.
    case stopBackground(String)
    /// The Store's: an extension's details, installing, updating or uninstalling it by name.
    case store(StoreAction)
    /// Reopens a form left unfinished, with what was typed.
    case openDraft(SavedDrafts.Form)
    /// Throws a form's draft away.
    case discardDraft(SavedDrafts.Form)
    /// Throws away the draft of the extension's form command with this settings key.
    case discardFormDraft(String)
    /// Moves a favorite past the one shown next to it, up or down.
    case moveFavorite(String, swappingWith: String)
    /// Opens the note in this file in the notes window.
    case openNote(URL)
    /// Moves the note in this file to the Trash.
    case deleteNote(URL)
    /// Copy Note As…'s menu, for a note with this text.
    case copyNoteAsMenu(String)
    /// A copy of the note in this file, opened in the notes window.
    case duplicateNote(URL)
    /// Moves every note to the Trash: always asked first, then done.
    case deleteAllNotes(confirmed: Bool)
    /// `ripcord pick`'s line at this index, handed back to the command.
    case pick(Int)
  }

  /// What a running app's ⌘K does to it, as Raycast's.
  public enum AppControl: Equatable, Sendable {
    case hide, quit, forceQuit, restart
  }

  public enum SnippetAction: Equatable, Sendable {
    /// `delete` asks; `confirmDelete` deletes.
    case paste, copy, edit, duplicate, delete, confirmDelete
    /// Export Snippet…: this one, in Raycast's JSON, where the save panel says.
    case export
    /// Delete All Snippets, always asked first, and its confirmation.
    case deleteAll, confirmDeleteAll
  }

  public enum ClipAction: Equatable, Sendable {
    case paste, copy, togglePin, delete
    /// Move Up or Down in Pinned: changes places with this pinned entry.
    case movePin(swappingWith: UUID)
    /// Pastes as Prefer Pasting as Plain Text doesn't: with the formatting when it's on.
    case pasteOtherFormat
    /// Pastes and brings the panel back where it was, as Raycast's Paste and Keep Window Open.
    case pasteKeepingOpen
    /// Delete All Entries, asked first, and its confirmation; pinned items stay.
    case deleteAll, confirmDeleteAll
    /// Delete Recent Entries…: its menu of times, then the entries from the last so many seconds,
    /// asked first, and its confirmation; pinned items stay.
    case deleteRecentMenu
    case deleteRecent(TimeInterval)
    case confirmDeleteRecent(TimeInterval)
    /// Raycast's Save as Snippet and Save as Quicklink: their forms, filled with the entry.
    case saveAsSnippet, saveAsQuicklink
    /// Save as File…: the text or image, written where the save panel says.
    case saveAsFile
    /// Edit: a form on the text; `confirmEdit` saves it once losing its formatting is agreed to.
    case edit, confirmEdit
  }

  public enum EmojiAction: Equatable, Sendable {
    case paste, copy, pasteKeepingOpen
  }

  public enum Kind: Equatable, Sendable {
    case application, calculator, quicklink, command, text, image, file, snippet
    case emoji, draft, script, note, line
    /// A row an extension's list answered.
    case extensionItem
    /// An extension in the Store's list.
    case storeExtension

    public var primaryAction: String {
      switch self {
      case .calculator: "Copy Answer"
      case .text, .image, .file, .snippet: "Paste to App"
      case .application: "Open Application"
      case .quicklink, .command: "Open Command"
      case .emoji: "Paste"
      case .draft: "Open Draft"
      case .script: "Run Script"
      case .note: "Open Note"
      case .line: "Select"
      case .extensionItem: "Open"
      case .storeExtension: "Show Details"
      }
    }
  }

  /// What ⌘K lists for this row, the primary action first.
  public var actions: [MenuAction] {
    if let menu { return menu }
    let primary = MenuAction(
      title: kind.primaryAction, symbol: "return", shortcut: "↵", action: action)
    switch action {
    case .copy where kind == .calculator:
      // Raycast's, without its history: Show History and Pin Calculation.
      return [
        primary,
        MenuAction(
          title: "Paste Answer", symbol: "return", shortcut: "⌘↵", action: .pasteText(title)),
        MenuAction(
          title: "Copy Question and Answer", symbol: "doc.on.doc", shortcut: "⌥⇧⌘C",
          action: .copy("\(subtitle) = \(title)")),
        MenuAction(
          title: "Put Answer in Search Bar", symbol: "text.cursor", shortcut: "⇧⌘↵",
          action: .setQuery(title), startsSection: true),
      ]
    case .open(let url) where kind == .application:
      // Raycast's, in its order and with its keys; Add to Favorites goes before Copy Path.
      // The index's, which keys the app's settings when it has one: opening the bundle here
      // took milliseconds of the first build of the root's rows, as every app is listed (#409).
      // An app the index read none for is still asked, as a bundle without Contents/Info.plist.
      let bundleID =
        settingsKey.flatMap { $0 == url.path ? nil : $0 } ?? Bundle(url: url)?.bundleIdentifier
      return [
        primary,
        MenuAction(
          title: "Show in Finder", symbol: "folder", shortcut: "⌘↵", action: .reveal(url)),
        MenuAction(
          title: "Show Info in Finder", symbol: "info.circle", shortcut: "⌘I",
          action: .showInfo(url)),
        MenuAction(
          title: "Show Package Contents", symbol: "folder", shortcut: "⌥⌘I",
          action: .open(url.appending(path: "Contents"))),
        MenuAction(
          title: "Copy Path", symbol: "doc.on.doc", shortcut: "⌥⌘C", action: .copy(url.path),
          startsSection: true),
        MenuAction(title: "Copy Name", symbol: "doc.on.doc", shortcut: "⌃⌘C", action: .copy(title)),
      ]
        + [
          bundleID.map {
            MenuAction(
              title: "Copy Bundle Identifier", symbol: "doc.on.doc", shortcut: "⇧⌘C",
              action: .copy($0))
          }
        ].compactMap { $0 } + [settingsKey.map(MenuAction.configure)].compactMap { $0 }
        + runningAppActions
    case .open(let url) where url.isFileURL:
      return [
        primary,
        // ⌘↵, as Raycast's; ⇧⌘F is Add to Favorites.
        MenuAction(
          title: "Show in Finder", symbol: "folder", shortcut: "⌘↵", action: .reveal(url)),
        MenuAction(
          title: "Copy Path", symbol: "doc.on.doc", shortcut: "⇧⌘C", action: .copy(url.path)),
      ] + [settingsKey.map(MenuAction.configure)].compactMap { $0 }
    case .open(let url):
      return [
        primary,
        MenuAction(
          title: "Copy URL", symbol: "doc.on.doc", shortcut: "⇧⌘C",
          action: .copy(url.absoluteString)),
      ]
    case .clip(let id, let clipAction):
      // Without the settings, as Clipboard History's rows carry their own menu.
      return Self.clipMenu(
        id: id, isPinned: isPinned, isText: kind == .text, link: nil,
        settings: ClipboardSettings(primaryAction: clipAction == .copy ? .copy : .paste))
    case .snippet(let index, _):
      // Raycast's, in its order and with its keys; its Pin and Share are left out.
      return [
        primary,
        MenuAction(
          title: "Copy to Clipboard", symbol: "doc.on.doc", shortcut: "⌘↵",
          action: .snippet(index, .copy)),
        MenuAction(
          title: "Edit Snippet", symbol: "pencil", shortcut: "⌘E", action: .snippet(index, .edit),
          startsSection: true),
        MenuAction(
          title: "Duplicate Snippet", symbol: "plus.square.on.square", shortcut: "⌘D",
          action: .snippet(index, .duplicate)),
        MenuAction(
          title: "Create Snippet", symbol: "plus", shortcut: "⌘N", action: .run(.createSnippet)),
        MenuAction(
          title: "Export Snippet…", symbol: "square.and.arrow.up", shortcut: "⌥⇧⌘S",
          action: .snippet(index, .export), startsSection: true),
        MenuAction(
          title: "Delete Snippet", symbol: "trash", shortcut: "⌃X",
          action: .snippet(index, .delete),
          isDestructive: true, startsSection: true),
        MenuAction(
          title: "Delete All Snippets", symbol: "trash", shortcut: "⌃⇧X",
          action: .snippet(index, .deleteAll), isDestructive: true),
        .configure(BuiltinCommand.searchSnippets.settingsKey),
      ]
    case .run(let command): return [primary, .configure(command.settingsKey)]
    case .system(let system, _): return [primary, .configure(system.settingsKey)]
    case .window(let layout): return [primary, .configure(layout.settingsKey)]
    case .runScript(let path): return [primary, .configure("script:\(path)")]
    case .openExtension(let key): return [primary, .configure(key)]
    default:
      return [primary]
    }
  }

  /// Raycast's, in its order and with its keys, on a running app's row only.
  private var runningAppActions: [MenuAction] {
    guard isRunning, let key = settingsKey else { return [] }
    return [
      MenuAction(
        title: "Hide Application", symbol: "eye.slash", shortcut: "⇧⌘H",
        action: .controlApp(key, .hide), startsSection: true),
      MenuAction(
        title: "Quit Application", symbol: "xmark.circle", shortcut: "⌃⇧Q",
        action: .controlApp(key, .quit)),
      MenuAction(
        title: "Force Quit Application", symbol: "xmark.circle", shortcut: "⌃⌥⇧Q",
        action: .controlApp(key, .forceQuit)),
      MenuAction(
        title: "Restart Application", symbol: "restart", shortcut: "⌘R",
        action: .controlApp(key, .restart)),
    ]
  }

  public let id: String
  public let title: String
  public let subtitle: String
  /// Shown as a chip after the title: an alias, or a Quicklink's keyword.
  public let keyword: String?
  public let kind: Kind
  public let action: Action
  /// A clipboard image's file, drawn as the row's icon.
  public var thumbnail: URL? = nil
  /// An SF Symbols name drawn as the row's icon, as a snippet's chosen one, or the name an
  /// extension's row gave for its own.
  public var symbol: String? = nil
  /// A color's name, drawn as a filled dot for the row's icon, as an extension's row may ask.
  public var dot: String? = nil
  /// A color as `#RRGGBB`, drawn as a swatch for the row's icon, as an extension's row may ask.
  public var swatch: String? = nil
  /// An extension's row: text for its right end, as a folder's path. A conversion's card:
  /// its rate and how old it is, a line each under the arrow.
  public var accessory: String? = nil
  /// An extension's row: the page whose site's favicon is its icon, once fetched.
  public var favicon: URL? = nil
  /// A snippet's tags, shown at the end of its row. A conversion's card: its two currencies.
  public var tags: [String] = []
  /// A Store row of Ripcord's own, whose tag is drawn apart from an author's, whatever it reads.
  public var isOfficial = false
  /// Its state in a word, as a Store row's "Installed": a chip apart from the tags, which name.
  public var status: String? = nil
  /// Its ⌘K actions when they depend on settings, as an extension row's do; nil works them out
  /// from `action`.
  public var menu: [MenuAction]? = nil
  /// An app's key in the settings, for Configure Command…; commands carry theirs in `action`.
  public var settingsKey: String? = nil
  /// An app that was running when the rows were made, for its Hide, Quit and Restart.
  public var isRunning = false
  /// The title's characters the query matched, by index into `Array(title)`, colored in the row;
  /// empty unless the root search found the row by its title.
  public var matched: [Int] = []

  /// What its alias and hotkey are kept under: an app's or a command's settings key, or a
  /// Quicklink's row ID; nil for rows that take neither.
  public var itemKey: String? {
    if let settingsKey { return settingsKey }
    switch action {
    case .run(let command): return command.settingsKey
    case .system(let action, _): return action.settingsKey
    case .window(let layout): return layout.settingsKey
    default: return kind == .quicklink ? id : nil
    }
  }

  /// What Suggestions counts opening this row as: its item, or the Quicklink a query was typed
  /// for ("g swift", or a fallback), whose row is the one Suggestions lists.
  public var rankingKey: String? {
    for prefix in ["quicklink-query:", "fallback:"] where id.hasPrefix(prefix) {
      return Quicklink(name: String(id.dropFirst(prefix.count)), url: "").rowID
    }
    return itemKey
  }

  /// A Clipboard History entry's ⌘K, as Raycast's: its pastes and copy first, Open in Browser for
  /// a link, then Edit for text, Pin Entry and the deletes. "to App" is the app the paste lands
  /// in. Only text has formatting to keep or leave out, so only text gets the plain-text wording
  /// and ⌃⌘↵. `pinnedAbove` and `pinnedBelow` are its neighbours in Pinned, for Move Up and Down
  /// as Favorites has them.
  public static func clipMenu(
    id: UUID, isPinned: Bool, isText: Bool, link: URL?, settings: ClipboardSettings,
    savesAsFile: Bool = false, pinnedAbove: UUID? = nil, pinnedBelow: UUID? = nil
  ) -> [MenuAction] {
    let plain = isText && settings.preferPlainText
    let paste = MenuAction(
      title: plain ? "Paste as Plain Text to App" : "Paste to App", symbol: "return",
      shortcut: settings.primaryAction == .copy ? "⌘↵" : "↵", action: .clip(id, .paste))
    let copy = MenuAction(
      title: "Copy to Clipboard", symbol: "doc.on.doc",
      shortcut: settings.primaryAction == .copy ? "↵" : "⌘↵", action: .clip(id, .copy))
    let other = MenuAction(
      title: plain ? "Paste to App" : "Paste as Plain Text to App", symbol: "return",
      shortcut: "⌃⌘↵", action: .clip(id, .pasteOtherFormat))
    return (settings.primaryAction == .copy ? [copy, paste] : [paste, copy]) + [
      MenuAction(
        title: "Paste and Keep Window Open", symbol: "return", shortcut: "⌥↵",
        action: .clip(id, .pasteKeepingOpen))
    ] + (isText ? [other] : [])
      + [
        link.map {
          MenuAction(
            title: "Open in Browser", symbol: "globe", shortcut: "⌘O", action: .open($0),
            startsSection: true)
        }
      ].compactMap { $0 }
      // Raycast's Edit, for text, above Pin Entry in its section.
      + (isText
        ? [
          MenuAction(
            title: "Edit", symbol: "pencil", shortcut: "⌘E", action: .clip(id, .edit),
            startsSection: true)
        ] : [])
      + [
        MenuAction(
          title: isPinned ? "Unpin Entry" : "Pin Entry", symbol: isPinned ? "pin.slash" : "pin",
          shortcut: "⌘.", action: .clip(id, .togglePin), startsSection: !isText),
        pinnedAbove.map {
          MenuAction(
            title: "Move Up in Pinned", symbol: "chevron.up", shortcut: "⌥⌘↑",
            action: .clip(id, .movePin(swappingWith: $0)))
        },
        pinnedBelow.map {
          MenuAction(
            title: "Move Down in Pinned", symbol: "chevron.down", shortcut: "⌥⌘↓",
            action: .clip(id, .movePin(swappingWith: $0)))
        },
      ].compactMap { $0 }
      // Raycast's Save as…, for text: a snippet, a link's Quicklink, or a file; an image's file.
      + (isText
        ? [
          MenuAction(
            title: "Save as Snippet", symbol: "text.quote", shortcut: "⌘S",
            action: .clip(id, .saveAsSnippet), startsSection: true)
        ] : [])
      + (link == nil
        ? []
        : [
          MenuAction(
            title: "Save as Quicklink", symbol: "link", shortcut: "⇧⌘S",
            action: .clip(id, .saveAsQuicklink))
        ])
      + (savesAsFile
        ? [
          MenuAction(
            title: "Save as File…", symbol: "square.and.arrow.down", shortcut: "⌥⇧⌘S",
            action: .clip(id, .saveAsFile), startsSection: !isText)
        ] : [])
      + [
        MenuAction(
          title: "Delete Entry", symbol: "trash", shortcut: "⌃X", action: .clip(id, .delete),
          isDestructive: true, startsSection: true),
        MenuAction(
          title: "Delete Recent Entries…", symbol: "clock", shortcut: "⇧⌘X",
          action: .clip(id, .deleteRecentMenu), isDestructive: true),
        MenuAction(
          title: "Delete All Entries", symbol: "trash", shortcut: "⌃⇧X",
          action: .clip(id, .deleteAll), isDestructive: true),
        .configure(BuiltinCommand.clipboardHistory.settingsKey),
      ]
  }

  /// Delete Recent Entries…' times, as Raycast's: the last 5, 15 or 30 minutes, 1 hour or 24 hours.
  public static func deleteRecentMenu(for id: UUID) -> [MenuAction] {
    let times: [(seconds: TimeInterval, title: String)] = [
      (300, "Last 5 Minutes"), (900, "Last 15 Minutes"), (1800, "Last 30 Minutes"),
      (3600, "Last Hour"), (86400, "Last 24 Hours"),
    ]
    return times.map {
      MenuAction(
        title: $0.title, symbol: "clock", shortcut: "", action: .clip(id, .deleteRecent($0.seconds))
      )
    }
  }

  /// The hotkeys in the settings by `itemKey`, for showing a row's.
  public static func hotkeys(items: [String: ItemSettings], quicklinks: [Quicklink])
    -> [String: String]
  {
    let fromItems = items.compactMapValues(\.hotkey)
    let fromLinks = quicklinks.compactMap { link in
      link.hotkey.map { (link.rowID, $0) }
    }
    return fromItems.merging(fromLinks) { first, _ in first }
  }
  public var isPinned = false
}

public struct SearchSection: Identifiable, Equatable, Sendable {
  public let title: String
  public let results: [SearchResult]
  /// The title, unless two sections can share one.
  public let id: String
  /// After the title and dimmer, as an extension's section may ask.
  public let subtitle: String

  public init(title: String, results: [SearchResult], id: String? = nil, subtitle: String = "") {
    self.title = title
    self.results = results
    self.id = id ?? title
    self.subtitle = subtitle
  }
}

public enum Search {
  /// The start screen for an empty query; otherwise one "Results" section.
  public static func sections(
    for query: String, apps: [AppEntry], quicklinks: [Quicklink],
    items: [String: ItemSettings] = [:], favorites: [String] = [],
    drafts: SavedDrafts = SavedDrafts(), scripts: [ScriptCommand] = [],
    extensions: [ExtensionCommand] = [], background: [BackgroundStatus] = [],
    pinnedRows: PinnedRows = .aboveFavorites, runningKeys: Set<String> = [],
    ranking: Ranking = Ranking(), dollarRates: Calculator.DollarRates? = nil,
    currency: String? = Locale.current.currency?.identifier, now: Date = .now
  ) -> [SearchSection] {
    let links = quicklinks.filter(\.isEnabled)
    let trimmed = query.trimmingCharacters(in: .whitespaces)
    guard trimmed.isEmpty else {
      // As typed: results trims it too, but a command's argument needs to see the space after
      // its title.
      let found = results(
        for: query, apps: apps, quicklinks: links, items: items, favorites: favorites,
        scripts: scripts, extensions: extensions, runningKeys: runningKeys, ranking: ranking,
        dollarRates: dollarRates, currency: currency)
      // A calculation gets a card of its own under Calculator, the fallbacks after it, as
      // Raycast's; anything else found goes between.
      let calculation = found.first { $0.kind == .calculator }
      let others = found.filter { $0.kind != .calculator }
      guard found.isEmpty || calculation != nil else {
        return [SearchSection(title: "Results", results: found)]
      }
      // Like Raycast's fallback commands: hand the whole query to each Quicklink, then to Search
      // Files and Search Snippets, so a query always has somewhere to go.
      let linkFallbacks = links.compactMap { link in
        link.url(for: trimmed).map { url in
          SearchResult(
            id: "fallback:\(link.name)", title: link.name, subtitle: url.host() ?? "",
            keyword: link.keyword, kind: .quicklink, action: .open(url))
        }
      }
      let commandFallbacks: [(BuiltinCommand, SearchResult.Action)] = [
        (.searchFiles, .searchFiles(trimmed)), (.searchSnippets, .searchSnippets(trimmed)),
      ]
      let fallbacks =
        linkFallbacks
        + commandFallbacks.compactMap { command, action in
          // Not "fallback:", which names a Quicklink for Suggestions.
          (items[command.settingsKey] ?? ItemSettings()).isEnabled
            ? SearchResult(
              id: "fallback-command:\(command.settingsKey)", title: command.title,
              subtitle: command.group, keyword: nil, kind: .command, action: action)
            : nil
        }
      return [
        SearchSection(title: "Calculator", results: calculation.map { [$0] } ?? []),
        SearchSection(title: "Results", results: others),
        SearchSection(title: "Use “\(trimmed)” with…", results: fallbacks),
      ].filter { !$0.results.isEmpty }
    }
    // Favorites first, as Raycast's; what's there isn't listed again below.
    let everything = candidates(
      apps: apps, quicklinks: links, items: items, scripts: scripts, extensions: extensions,
      runningKeys: runningKeys
    ).map(\.result)
    let byKey = Dictionary(
      everything.compactMap { result in result.itemKey.map { ($0, result) } },
      uniquingKeysWith: { first, _ in first })
    let shown = shownFavorites(favorites, among: Set(byKey.keys))
    let favored = shown.compactMap { byKey[$0] }
    // Raycast's five, from what's listed (on) and not a favorite already.
    let suggested = ranking.top(5, among: Set(byKey.keys).subtracting(shown), now: now)
    let decorate = { (result: SearchResult) in
      withFavoriteActions(result, favorites: shown, ranking: ranking)
    }
    // Then everything else, as Raycast lists every command and app under its Suggestions: the
    // commands by what they belong to, then the apps, each once.
    var seen = Set(shown).union(suggested)
    let rest = everything.filter { result in
      guard let key = result.itemKey, result.kind != .quicklink else { return false }
      return seen.insert(key).inserted
    }
    let commands = rest.filter { $0.kind != .application }.sorted {
      let group = $0.subtitle.localizedStandardCompare($1.subtitle)
      return group == .orderedSame
        ? $0.title.localizedStandardCompare($1.title) == .orderedAscending
        : group == .orderedAscending
    }
    let applications = rest.filter { $0.kind == .application }.sorted {
      $0.title.localizedStandardCompare($1.title) == .orderedAscending
    }
    // On, an extension's background command stays pinned with the way to turn it off, in one
    // section, Active: at the top, or under Favorites.
    let active = backgroundRows(background, now: now)
    let pinned =
      active.isEmpty ? [] : [SearchSection?(SearchSection(title: "Active", results: active))]
    let above = pinnedRows == .aboveFavorites
    let sections: [SearchSection?] =
      (above ? pinned : [])
      + [
        draftSection(drafts, extensions: extensions),
        SearchSection(title: "Favorites", results: favored.map(decorate)),
      ]
      + (above ? [] : pinned)
      + [
        SearchSection(
          title: "Suggestions", results: suggested.compactMap { byKey[$0] }.map(decorate)),
        SearchSection(
          title: "Quicklinks",
          results: links.compactMap(result(for:)).filter {
            !shown.contains($0.itemKey ?? "") && !suggested.contains($0.itemKey ?? "")
          }.map(decorate)),
        SearchSection(title: "Commands", results: commands.map(decorate)),
        SearchSection(title: "Applications", results: applications.map(decorate)),
      ]
    return sections.compactMap { $0 }.filter { !$0.results.isEmpty }
  }

  /// Running Applications' list: the apps running now, by name, matched as the root search
  /// matches apps. An app the index never scanned can't be a favorite or turned off: Settings
  /// doesn't list it to undo either.
  public static func runningSections(
    for query: String, running: [AppEntry], scanned: Set<String>,
    items: [String: ItemSettings] = [:], favorites: [String] = []
  ) -> [SearchSection] {
    let trimmed = query.trimmingCharacters(in: .whitespaces)
    // One row per app, though a second copy or a helper can share its key.
    var seen = Set<String>()
    let unique = running.filter { seen.insert($0.settingsKey).inserted }
    let shared = sharedNames(unique)
    let home = NSHomeDirectory()
    let rows = unique.enumerated().compactMap { index, app -> (Int, Int, SearchResult)? in
      let alias = items[app.settingsKey]?.alias
      let names = app.names + [alias].compactMap { $0 }
      let score = trimmed.isEmpty ? 0 : names.compactMap { Fuzzy.score(trimmed, in: $0) }.max()
      guard let score else { return nil }
      let row = result(for: app, alias: alias, shared: shared, home: home, isRunning: true)
      guard scanned.contains(app.settingsKey) else { return (score, index, row) }
      // Without Move Favorite: Favorites' order isn't shown here to move through.
      var decorated = withFavoriteActions(row, favorites: favorites)
      decorated.menu = decorated.actions.filter {
        if case .moveFavorite = $0.action { false } else { true }
      }
      return (score, index, decorated)
    }
    .sorted { ($0.0, -$0.1) > ($1.0, -$1.1) }
    .map(\.2)
    return rows.isEmpty ? [] : [SearchSection(title: "Running", results: rows)]
  }

  /// Search Files' list: the files Spotlight found, in its order (lately used first); with nothing
  /// typed, the ones used lately. Each shows where it is, from the home folder as `~`.
  public static func fileSections(
    for query: String, files: [URL], home: String = NSHomeDirectory()
  ) -> [SearchSection] {
    var seen = Set<String>()
    let rows = files.filter { seen.insert($0.path).inserted }.map { url -> SearchResult in
      let folder = url.deletingLastPathComponent().path
      let shown = folder.hasPrefix(home) ? "~" + folder.dropFirst(home.count) : folder
      // Raycast's File Search actions, in its order.
      let menu = [
        MenuAction(
          title: "Open", symbol: "arrow.up.forward.app", shortcut: "↵", action: .open(url)),
        MenuAction(title: "Show in Finder", symbol: "folder", shortcut: "⌘↵", action: .reveal(url)),
        MenuAction(
          title: "Show Info in Finder", symbol: "info.circle", shortcut: "⌘I",
          action: .showInfo(url)),
        MenuAction(
          title: "Copy Name", symbol: "doc.on.doc", shortcut: "⌥⌘C",
          action: .copy(url.lastPathComponent), startsSection: true),
        MenuAction(
          title: "Copy Path", symbol: "doc.on.doc", shortcut: "⇧⌘C", action: .copy(url.path)),
      ]
      return SearchResult(
        id: "file:\(url.path)", title: url.lastPathComponent, subtitle: shown, keyword: nil,
        kind: .file, action: .open(url), menu: menu)
    }
    let title = query.trimmingCharacters(in: .whitespaces).isEmpty ? "Recent Files" : "Files"
    return rows.isEmpty ? [] : [SearchSection(title: title, results: rows)]
  }

  /// The favorites that can be listed, once each, in the user's order: one for an app that's
  /// gone, or a key written twice by hand, isn't shown and doesn't take a place.
  static func shownFavorites(_ favorites: [String], among listed: Set<String>) -> [String] {
    favorites.enumerated().filter { index, key in
      listed.contains(key) && favorites.firstIndex(of: key) == index
    }.map(\.element)
  }

  /// `favorites` with `key` and `other` trading places, so a move skips keys that aren't shown.
  public static func swappingFavorite(_ key: String, with other: String, in favorites: [String])
    -> [String]
  {
    favorites.map { $0 == key ? other : $0 == other ? key : $0 }
  }

  /// `favorites` with `key` added at the end, or taken out.
  public static func togglingFavorite(_ key: String, in favorites: [String]) -> [String] {
    favorites.contains(key) ? favorites.filter { $0 != key } : favorites + [key]
  }

  /// The row's ⌘K actions with Add to Favorites, or a favorite's Remove and Move, as Raycast's
  /// list them; rows that can't be one stay as they are.
  /// Raycast's Disable Command goes last, and Reset Ranking after Configure Command…, on an item
  /// Suggestions ranks.
  static func withFavoriteActions(
    _ result: SearchResult, favorites: [String], ranking: Ranking = Ranking()
  ) -> SearchResult {
    guard let key = result.itemKey else { return result }
    let favorite: [MenuAction] =
      if let index = favorites.firstIndex(of: key) {
        [
          MenuAction(
            title: "Remove from Favorites", symbol: "star", shortcut: "⇧⌘F",
            action: .toggleFavorite(key), startsSection: true)
        ]
          + (index > 0
            ? [
              MenuAction(
                title: "Move Favorite Up", symbol: "chevron.up", shortcut: "⌥⌘↑",
                action: .moveFavorite(key, swappingWith: favorites[index - 1]))
            ] : [])
          + (index < favorites.count - 1
            ? [
              MenuAction(
                title: "Move Favorite Down", symbol: "chevron.down", shortcut: "⌥⌘↓",
                action: .moveFavorite(key, swappingWith: favorites[index + 1]))
            ] : [])
      } else {
        [
          MenuAction(
            title: "Add to Favorites", symbol: "star", shortcut: "⇧⌘F",
            action: .toggleFavorite(key), startsSection: true)
        ]
      }
    // Before the row's second section, as an app's Copy Path, or else above Configure Command…,
    // which Raycast keeps last.
    let actions = result.actions
    let configure = actions.last.flatMap { last -> MenuAction? in
      if case .configureMenu = last.action { last } else { nil }
    }
    let cut =
      actions.indices.dropFirst().first { actions[$0].startsSection }
      ?? actions.count - (configure == nil ? 0 : 1)
    // Last and red, as Raycast's. Not on a script, which Settings lists only by its folder:
    // there'd be no turning it back on.
    let disable = result.kind != .script ? [MenuAction.disable(key)] : []
    var menu = Array(actions[..<cut]) + favorite + Array(actions[cut...])
    if ranking.uses[key] != nil {
      let configured = menu.firstIndex {
        if case .configureMenu = $0.action { true } else { false }
      }
      menu.insert(
        MenuAction(
          title: "Reset Ranking", symbol: "arrow.uturn.backward", shortcut: "",
          action: .resetRanking(key)),
        at: configured.map { $0 + 1 } ?? menu.count)
    }
    var decorated = result
    decorated.menu = menu + disable
    return decorated
  }

  /// Calculator first, then a Quicklink whose keyword starts the query, then fuzzy matches by
  /// their class of match (`Fuzzy.match`), and within it by how well they match plus what use
  /// adds (`Ranking.boost`). An exactly typed alias is in the top class, as a whole name is.
  public static func results(
    for query: String, apps: [AppEntry], quicklinks: [Quicklink],
    items: [String: ItemSettings] = [:], favorites: [String] = [],
    scripts: [ScriptCommand] = [], extensions: [ExtensionCommand] = [],
    runningKeys: Set<String> = [], ranking: Ranking = Ranking(),
    dollarRates: Calculator.DollarRates? = nil,
    currency: String? = Locale.current.currency?.identifier
  ) -> [SearchResult] {
    let trimmed = query.trimmingCharacters(in: .whitespaces)
    guard !trimmed.isEmpty else { return [] }
    let links = quicklinks.filter(\.isEnabled)

    let arithmetic = Calculator.evaluate(trimmed).map { value in
      let text = Calculator.format(value)
      return SearchResult(
        id: "calculator", title: text, subtitle: trimmed, keyword: nil, kind: .calculator,
        action: .copy(text))
    }
    // "$17" in the Mac's own currency, as Raycast converts it.
    let conversion =
      arithmetic != nil
      ? nil
      : dollarRates.flatMap { rates in
        currency.flatMap { currency in
          Calculator.convert(trimmed, to: currency, at: rates).map { text in
            var result = SearchResult(
              id: "calculator", title: text, subtitle: trimmed, keyword: nil, kind: .calculator,
              action: .copy(text))
            result.tags = ["USD", currency].map {
              Locale.current.localizedString(forCurrencyCode: $0) ?? $0
            }
            result.accessory = [
              Calculator.rate(to: currency, at: rates), Calculator.updated(rates),
            ]
            .compactMap { $0 }.joined(separator: "\n")
            return result
          }
        }
      }
    let calculation = arithmetic ?? conversion

    let expanded = links.compactMap { link -> SearchResult? in
      // Keywords and aliases are stored as typed; a stray trailing space must not break them.
      guard let keyword = link.keyword?.trimmingCharacters(in: .whitespaces), !keyword.isEmpty,
        trimmed.hasPrefix(keyword + " ")
      else { return nil }
      let argument = trimmed.dropFirst(keyword.count + 1).trimmingCharacters(in: .whitespaces)
      guard !argument.isEmpty, let url = link.url(for: argument) else { return nil }
      return SearchResult(
        id: "quicklink-query:\(link.name)", title: argument, subtitle: link.name,
        keyword: keyword, kind: .quicklink, action: .open(url))
    }

    // "search files report", or its alias and the name, as a Quicklink takes its query.
    let filesFor = typedArguments(after: .searchFiles, in: trimmed, items: items)
      .first { !$0.isEmpty }
      .map {
        SearchResult(
          id: "search-files-for", title: "Search Files for “\($0)”",
          subtitle: BuiltinCommand.searchFiles.group, keyword: nil, kind: .command,
          action: .searchFiles($0))
      }

    let everything = candidates(
      apps: apps, quicklinks: links, items: items, scripts: scripts, extensions: extensions,
      runningKeys: runningKeys)
    let shown = shownFavorites(favorites, among: Set(everything.compactMap(\.result.itemKey)))
    let now = Date.now
    let needle = Fuzzy.needle(trimmed)
    let ranked =
      everything
      .compactMap { candidate -> (own: Int, score: Int, result: SearchResult, byTitle: Bool)? in
        // The first name is the title, kept apart to color a row its title found best.
        let title = Fuzzy.match(needle, in: candidate.names[0])
        let named = candidate.names.dropFirst().reduce(title) { best, name in
          Fuzzy.match(needle, in: name).map { max(best ?? $0, $0) } ?? best
        }
        // The alias ranks as one more name: typed whole it's the top class, its start the
        // second. Trimmed, as it's stored as typed.
        let alias = candidate.alias.flatMap {
          Fuzzy.match(needle, in: $0.trimmingCharacters(in: .whitespaces))
        }
        let own = alias.map { max(named ?? $0, $0) } ?? named
        // Not colored when the alias was typed whole and the title wasn't ("sf" for Safari).
        let aliasTyped = (alias ?? .min) >= Fuzzy.exactClass
        let byTitle = title.map { $0 == named && ($0 >= Fuzzy.exactClass || !aliasTyped) } ?? false
        // As Raycast, a command is found by the name of what it belongs to too ("notes" lists
        // Notes'), below anything matched by its own name.
        let group =
          own == nil && [.command, .script].contains(candidate.result.kind)
          ? Fuzzy.match(needle, in: candidate.result.subtitle) : nil
        guard let score = own ?? group else { return nil }
        // Once per row, not on every comparison.
        let boost = candidate.result.rankingKey.map {
          ranking.boost(of: $0, for: trimmed, now: now)
        }
        return (own == nil ? 0 : 1, score + (boost ?? 0), candidate.result, byTitle)
      }
      .sorted { ($0.own, $0.score, $1.result.title) > ($1.own, $1.score, $0.result.title) }
      .prefix(30)
      // Only the rows shown: an app's actions read its bundle, and tracing a match back costs.
      .map { row in
        var result = withFavoriteActions(row.result, favorites: shown, ranking: ranking)
        if row.byTitle {
          result.matched = Fuzzy.positions(needle, in: result.title)
        }
        return result
      }

    // "set volume 40", as Raycast's Set Volume takes a level.
    let volume = typedArguments(
      after: SystemAction.setVolume.title, key: SystemAction.setVolume.settingsKey, in: trimmed,
      items: items
    ).lazy.compactMap(SystemAction.volumePercent(from:)).first
      // A preset's level is its own row already.
      .flatMap { percent in
        SystemAction.allCases.contains { $0.volumePercent == percent } ? nil : percent
      }.map {
        SearchResult(
          id: "set-volume-typed", title: "Set Volume to \($0)%", subtitle: "System Actions",
          keyword: nil, kind: .command, action: .setVolume($0))
      }
    let timed: [SearchResult] = [filesFor, volume].compactMap { $0 }
    return [calculation].compactMap { $0 } + expanded + timed
      + ranked
  }

  typealias Candidate = (names: [String], alias: String?, result: SearchResult)

  /// Every item the root search can list, enabled ones only: apps, Quicklinks, Ripcord's
  /// commands, System Actions, window layouts, script commands and extensions' commands.
  static func candidates(
    apps: [AppEntry], quicklinks links: [Quicklink], items: [String: ItemSettings],
    scripts: [ScriptCommand] = [], extensions: [ExtensionCommand] = [],
    runningKeys: Set<String> = []
  ) -> [Candidate] {
    let listed = apps.filter { (items[$0.settingsKey] ?? ItemSettings()).isEnabled }
    let shared = sharedNames(listed)
    let home = NSHomeDirectory()
    let appCandidates: [Candidate] = listed.map { app in
      let alias = items[app.settingsKey]?.alias
      let row = result(
        for: app, alias: alias, shared: shared, home: home,
        isRunning: runningKeys.contains(app.settingsKey))
      return (app.names, alias, row)
    }
    let linkCandidates: [Candidate] = links.compactMap { link in
      result(for: link).map { ([link.name], link.keyword, $0) }
    }
    let commandCandidates: [Candidate] = BuiltinCommand.allCases.compactMap { command in
      let settings = items[command.settingsKey] ?? ItemSettings()
      guard settings.isEnabled else { return nil }
      return ([command.title], settings.alias, result(for: command, alias: settings.alias))
    }
    let systemCandidates: [Candidate] = SystemAction.allCases.compactMap { action in
      let settings = items[action.settingsKey] ?? ItemSettings()
      guard settings.isEnabled else { return nil }
      return ([action.title], settings.alias, result(for: action, alias: settings.alias))
    }
    let windowCandidates: [Candidate] = WindowLayout.allCases.compactMap { layout in
      let settings = items[layout.settingsKey] ?? ItemSettings()
      guard settings.isEnabled else { return nil }
      return ([layout.title], settings.alias, result(for: layout, alias: settings.alias))
    }
    let scriptCandidates: [Candidate] = scripts.compactMap { script in
      let settings = items[script.settingsKey] ?? ItemSettings()
      guard settings.isEnabled else { return nil }
      return (
        [script.title], settings.alias,
        SearchResult(
          id: "script:\(script.url.path)", title: script.title, subtitle: script.packageName,
          keyword: settings.alias, kind: .script, action: .runScript(script.url.path),
          symbol: script.icon, settingsKey: script.settingsKey)
      )
    }
    let extensionCandidates: [Candidate] = extensions.compactMap { command in
      let settings = items[command.settingsKey] ?? ItemSettings()
      // Its own switch, and its extension's.
      let whole = items[ExtensionCommand.settingsKey(of: command.manifest)] ?? ItemSettings()
      guard settings.isEnabled, whole.isEnabled else { return nil }
      return (
        [command.command.title], settings.alias ?? command.command.keyword,
        SearchResult(
          id: command.settingsKey, title: command.command.title, subtitle: command.manifest.title,
          keyword: settings.alias ?? command.command.keyword, kind: .command,
          action: .openExtension(command.settingsKey), thumbnail: command.icon,
          menu: command.ownMenu, settingsKey: command.settingsKey)
      )
    }
    return appCandidates + linkCandidates + commandCandidates + systemCandidates
      + windowCandidates + scriptCandidates + extensionCandidates
  }

  /// Search Script Commands' list: the Script Commands alone, by name with nothing typed, best
  /// match first otherwise, each run as from the root search.
  public static func scriptCommandSections(
    for query: String, scripts: [ScriptCommand], items: [String: ItemSettings]
  ) -> [SearchSection] {
    let trimmed = query.trimmingCharacters(in: .whitespaces)
    let rows = candidates(apps: [], quicklinks: [], items: items, scripts: scripts)
      .filter { $0.result.kind == .script }
    let results =
      trimmed.isEmpty
      ? rows.map(\.result).sorted {
        $0.title.localizedStandardCompare($1.title) == .orderedAscending
      }
      : rows.compactMap { row -> (score: Int, result: SearchResult)? in
        let names = row.names + [row.alias, row.result.subtitle].compactMap { $0 }
        return names.compactMap { Fuzzy.score(trimmed, in: $0) }.max().map { ($0, row.result) }
      }
      .sorted { ($0.score, $1.result.title) > ($1.score, $0.result.title) }
      .map(\.result)
    return results.isEmpty ? [] : [SearchSection(title: "Script Commands", results: results)]
  }

  /// What's typed after `command`'s title or alias and a space, trimmed, for each of the two
  /// that starts the query; none when the command is switched off.
  private static func typedArguments(
    after command: BuiltinCommand, in query: String, items: [String: ItemSettings]
  ) -> [String] {
    typedArguments(after: command.title, key: command.settingsKey, in: query, items: items)
  }

  /// What's typed after `title`, or the alias kept under `key`, and a space.
  private static func typedArguments(
    after title: String, key: String, in query: String, items: [String: ItemSettings]
  ) -> [String] {
    let settings = items[key] ?? ItemSettings()
    guard settings.isEnabled else { return [] }
    return [title, settings.alias]
      .compactMap { $0?.trimmingCharacters(in: .whitespaces) }
      .filter { !$0.isEmpty && query.lowercased().hasPrefix($0.lowercased() + " ") }
      .map { String(query.dropFirst($0.count + 1)).trimmingCharacters(in: .whitespaces) }
  }

  /// Clipboard History's list: pinned items, then the rest by the day they were last copied,
  /// newest first, each kept to items whose text contains the query. Images match "image",
  /// their file name or the text read from them.
  public static func clipboardSections(
    for query: String, history: ClipboardHistory, type: ClipType? = nil, now: Date = .now,
    calendar: Calendar = .current
  ) -> [SearchSection] {
    let trimmed = query.trimmingCharacters(in: .whitespaces)
    let items = type.map { type in history.items.filter { type.matches($0.content) } }
    // Only unfiltered: a filtered Pinned's neighbour on screen isn't the neighbour in the order.
    let pins =
      trimmed.isEmpty && type == nil ? history.items.filter(\.isPinned).map(\.id) : []
    func menu(_ item: ClipItem, isText: Bool, link: URL? = nil, savesAsFile: Bool = false)
      -> [MenuAction]
    {
      let index = pins.firstIndex(of: item.id)
      return SearchResult.clipMenu(
        id: item.id, isPinned: item.isPinned, isText: isText, link: link,
        settings: history.settings, savesAsFile: savesAsFile,
        pinnedAbove: index.flatMap { $0 > 0 ? pins[$0 - 1] : nil },
        pinnedBelow: index.flatMap { $0 < pins.count - 1 ? pins[$0 + 1] : nil })
    }
    let matches = (items ?? history.items).compactMap {
      item -> (item: ClipItem, result: SearchResult)? in
      let id = "clip:\(item.id)"
      let action = SearchResult.Action.clip(
        item.id, history.settings.primaryAction == .copy ? .copy : .paste)
      switch item.content {
      case .text(let text):
        guard trimmed.isEmpty || text.localizedStandardContains(trimmed) else { return nil }
        // All of it on one line, as Raycast shows it, so a second line isn't hidden.
        let line = text.drop(while: \.isWhitespace).prefix(1000)
          .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return (
          item,
          SearchResult(
            id: id, title: String(line.prefix(200)), subtitle: "", keyword: nil, kind: .text,
            action: action,
            menu: menu(
              item, isText: true,
              link: ClipType.isLink(text)
                ? URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)) : nil,
              savesAsFile: true), isPinned: item.isPinned)
        )
      case .image(_, let width, let height):
        // A copied file goes by its name, as Raycast lists it; a pasted image by its size.
        let title = item.name ?? "Image"
        guard
          trimmed.isEmpty || "image".localizedStandardContains(trimmed)
            || title.localizedStandardContains(trimmed)
            // The text read from it, as Raycast's Text Recognition finds an image by.
            || item.recognizedText?.localizedStandardContains(trimmed) == true
        else { return nil }
        return (
          item,
          SearchResult(
            id: id, title: title, subtitle: item.name == nil ? "\(width)×\(height)" : "",
            keyword: nil, kind: .image,
            action: action, thumbnail: history.imageURL(of: item),
            menu: menu(item, isText: false, savesAsFile: true), isPinned: item.isPinned)
        )
      case .files(let paths):
        // By name, as Raycast lists a copied file, with the folder it's in beside it.
        let title = item.name ?? "\(paths.count) Files"
        guard
          trimmed.isEmpty || "file".localizedStandardContains(trimmed)
            || title.localizedStandardContains(trimmed)
            || paths.contains(where: { $0.localizedStandardContains(trimmed) })
        else { return nil }
        let folder = paths.first.map {
          tildePath((($0 as NSString).deletingLastPathComponent), home: NSHomeDirectory())
        }
        return (
          item,
          SearchResult(
            id: id, title: title, subtitle: folder ?? "", keyword: nil, kind: .file,
            action: action, thumbnail: paths.first.map { URL(fileURLWithPath: $0) },
            menu: menu(item, isText: false), isPinned: item.isPinned)
        )
      }
    }
    let yesterday = calendar.date(byAdding: .day, value: -1, to: now) ?? now
    func day(of item: ClipItem) -> String {
      if calendar.isDate(item.date, inSameDayAs: now) { return "Today" }
      return calendar.isDate(item.date, inSameDayAs: yesterday) ? "Yesterday" : "Earlier"
    }
    let pinned = matches.filter(\.item.isPinned).map(\.result)
    let unpinned = matches.filter { !$0.item.isPinned }
    let days = ["Today", "Yesterday", "Earlier"].map { title in
      SearchSection(
        title: title, results: unpinned.filter { day(of: $0.item) == title }.map(\.result))
    }
    return ([SearchSection(title: "Pinned", results: pinned)] + days).filter { !$0.results.isEmpty }
  }

  /// Search Snippets' list: snippets whose name, keyword or text contains the query, by name; an
  /// exactly typed keyword comes first. Snippets with no text yet are left out.
  /// `tag`, when set, keeps only the snippets carrying it.
  public static func snippetSections(
    for query: String, snippets: [Snippet], tag: String? = nil
  ) -> [SearchSection] {
    let trimmed = query.trimmingCharacters(in: .whitespaces)
    func title(_ snippet: Snippet) -> String {
      snippet.name.isEmpty ? "Untitled Snippet" : snippet.name
    }
    func keyword(_ snippet: Snippet) -> String? {
      snippet.keyword?.trimmingCharacters(in: .whitespaces).nilIfEmpty
    }
    let matches = snippets.enumerated().filter { _, snippet in
      !snippet.text.isEmpty && (tag.map { snippet.tags?.contains($0) == true } ?? true)
        && (trimmed.isEmpty
          || ([snippet.name, snippet.text] + [keyword(snippet)].compactMap { $0 }
            + (snippet.tags ?? []))
            .contains { $0.localizedStandardContains(trimmed) })
    }
    let sorted = matches.sorted { a, b in
      let exact = [a, b].map {
        keyword($0.element)?.caseInsensitiveCompare(trimmed) == .orderedSame
      }
      if exact[0] != exact[1] { return exact[0] }
      return title(a.element).localizedStandardCompare(title(b.element)) == .orderedAscending
    }
    let results = sorted.map { index, snippet in
      SearchResult(
        // By position: a new snippet's name is empty, and names may repeat.
        id: "snippet:\(index)", title: title(snippet),
        subtitle: "", keyword: keyword(snippet), kind: .snippet,
        action: .snippet(index, .paste), symbol: snippet.icon ?? "doc", tags: snippet.tags ?? [])
    }
    return results.isEmpty ? [] : [SearchSection(title: "Snippets", results: results)]
  }

  /// `path` with the home folder written `~`; a sibling such as /Users/alex for /Users/al is
  /// left alone.
  public static func tildePath(_ path: String, home: String) -> String {
    path == home || path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
  }

  /// Every app, Quicklink, command and system action the Shortcuts page lists, by section. Disabled
  /// items are included so they can be turned back on; an app found twice is listed once.
  public static func catalog(apps: [AppEntry], quicklinks: [Quicklink]) -> [CatalogSection] {
    let uniqueApps = Dictionary(apps.map { ($0.settingsKey, $0) }) { first, _ in first }.values
      .sorted { $0.names[0].localizedStandardCompare($1.names[0]) == .orderedAscending }
    return [
      CatalogSection(
        title: "Applications",
        entries: uniqueApps.map {
          CatalogEntry(
            target: .item($0.settingsKey), title: $0.names[0], kind: .application, appURL: $0.url)
        }),
      CatalogSection(
        title: "Quicklinks",
        entries: quicklinks.indices.map {
          CatalogEntry(
            target: .quicklink($0), title: quicklinks[$0].name, kind: .quicklink, appURL: nil)
        }),
      CatalogSection(
        title: "Ripcord",
        entries: BuiltinCommand.allCases.map {
          CatalogEntry(target: .item($0.settingsKey), title: $0.title, kind: .command, appURL: nil)
        }),
      CatalogSection(
        title: "System Actions",
        entries: SystemAction.allCases.map {
          CatalogEntry(target: .item($0.settingsKey), title: $0.title, kind: .command, appURL: nil)
        }),
      CatalogSection(
        title: "Window Management",
        entries: WindowLayout.allCases.map {
          CatalogEntry(target: .item($0.settingsKey), title: $0.title, kind: .command, appURL: nil)
        }),
    ]
  }

  /// The names, lowercased, that more than one of `apps` shows. Worked out once per list, not
  /// per row.
  static func sharedNames(_ apps: [AppEntry]) -> Set<String> {
    let counts = Dictionary(apps.map { ($0.names[0].lowercased(), 1) }, uniquingKeysWith: +)
    return Set(counts.filter { $0.value > 1 }.keys)
  }

  /// Where apps are kept, and the folders there that hold many apps rather than one maker's.
  /// Where an app is, beside its name, as dupin shows it: its folder, home as ~
  /// (/Applications, ~/Applications, /Applications/floatype); its whole path when another listed
  /// app shares its name (macOS 27's two "Siri"s), as Raycast tells them apart. `path` as found:
  /// Floatype's Settings is a symlink into /Library/Input Methods.
  static func subtitle(forAppAt path: String, named name: String, shared: Set<String>, home: String)
    -> String
  {
    guard !shared.contains(name.lowercased()) else { return tildePath(path, home: home) }
    // Plain string work: this runs for every app on every keystroke.
    guard let slash = path.lastIndex(of: "/") else { return "" }
    return tildePath(String(path[..<slash]), home: home)
  }

  /// `shared` from `sharedNames` of the list it's in.
  private static func result(
    for app: AppEntry, alias: String?, shared: Set<String>, home: String, isRunning: Bool
  ) -> SearchResult {
    // Once: a URL works its path out anew each time.
    let path = app.url.path
    var row = SearchResult(
      id: path, title: app.names[0],
      subtitle: subtitle(forAppAt: path, named: app.names[0], shared: shared, home: home),
      keyword: alias, kind: .application, action: .open(app.url), settingsKey: app.settingsKey)
    row.isRunning = isRunning
    return row
  }

  private static func result(for link: Quicklink) -> SearchResult? {
    link.url(for: "").map { url in
      SearchResult(
        id: link.rowID, title: link.name, subtitle: url.host() ?? "",
        keyword: link.keyword, kind: .quicklink, action: .open(url))
    }
  }

  private static func result(for layout: WindowLayout, alias: String?) -> SearchResult {
    SearchResult(
      id: layout.settingsKey, title: layout.title, subtitle: "Window Management", keyword: alias,
      kind: .command, action: .window(layout))
  }

  private static func result(for action: SystemAction, alias: String?) -> SearchResult {
    SearchResult(
      id: action.settingsKey, title: action.title, subtitle: "System Actions", keyword: alias,
      kind: .command, action: .system(action))
  }

  /// A command's own row, as the root search lists it.
  public static func row(for command: BuiltinCommand) -> SearchResult {
    result(for: command, alias: nil)
  }

  private static func result(for command: BuiltinCommand, alias: String?) -> SearchResult {
    SearchResult(
      id: "command:\(command)", title: command.title, subtitle: command.group, keyword: alias,
      kind: .command, action: .run(command))
  }
}

extension String {
  fileprivate var nilIfEmpty: String? { isEmpty ? nil : self }
}
