import AppKit
import Carbon
import RipcordControl
import RipcordCore
import SwiftUI

/// The Store's list while it loads, or why it couldn't.
enum StoreStatus: Equatable {
  case loading, ready
  case failed(String)
}

/// The extension whose details the Store shows, and the version of it installed, if any.
struct StoreDetail {
  let entry: Store.Entry
  let installed: String?
  let icon: URL?
}

/// Raycast's in-panel alert: Return runs `action`, Esc cancels.
struct Confirmation {
  /// Whose icon the card shows.
  enum Icon {
    case command(BuiltinCommand)
    case system(SystemAction)
    case script
    /// An extension's icon, or the app it's for.
    case file(URL?)
  }

  let icon: Icon
  let title: String
  let message: String
  let confirmTitle: String
  let action: SearchResult.Action
  /// A red confirm button, for what can't be undone; installing isn't.
  var isDestructive = true
  /// The `ripcord ext` question this card is, whose command waits on the answer.
  var questionToken: UUID?
}

/// Configure Command's Set Hotkey… or Set Alias…, open over the panel as Raycast's are.
struct ConfigureEditor {
  enum Kind { case hotkey, alias }

  let kind: Kind
  let settingsKey: String
  /// The row it's for, named with its icon at the bottom of the card.
  let row: SearchResult
  /// The row selected when it opened, selected again when it closes: in a command's own list
  /// that's a clip or snippet, where `row` is the command.
  let selectedID: String
  var alias = ""
  /// The hotkey set, shown as keycaps; nil when there's none yet.
  var hotkey: String?
  /// The modifiers held while recording a hotkey.
  var modifiers: NSEvent.ModifierFlags = []
  /// Why the keys pressed can't be the hotkey.
  var problem: String?
}

/// The ⌘K actions of a row, or the root menu behind the footer's left button.
/// A dropdown's open list, as Raycast's: its choices, what's typed to filter them, and the
/// highlighted one. A form's dropdown and a list's filter at the search bar's end both open one.
struct FormMenu {
  struct Choice: Equatable {
    var title: String
    var value: String
    /// A line above it, as above New Group….
    var startsSection = false
    /// A Tabler icon before the title, by `Glyph`'s name.
    var icon: String?
  }

  /// A list's filter, which the search field's keys go to while it's open.
  static let filterID = "filter"

  /// The dropdown it belongs to, by its field's name.
  var id: String
  var choices: [Choice]
  var filter = ""
  /// By the keys; `point(at:)` for the pointer's.
  var highlight = 0 { didSet { byPointer = false } }
  /// Whether the pointer set the highlight: the list scrolls to it only for the keys, or its
  /// rows would run under a resting pointer.
  private(set) var byPointer = false
  var placeholder = "Search…"
  /// The list's width; nil for its dropdown's.
  var width: CGFloat?
  /// Its right edge on the dropdown's, for one at the panel's right end.
  var trailing = false
  var pick: (String) -> Void

  mutating func point(at index: Int) {
    highlight = index
    byPointer = true
  }

  var shown: [Choice] {
    filter.isEmpty
      ? choices : choices.filter { $0.title.localizedCaseInsensitiveContains(filter) }
  }
}

struct OpenMenu {
  let title: String
  /// Every action; `shown` is what the filter leaves.
  let items: [MenuAction]
  let isRoot: Bool
  var selection = 0
  /// "Search for actions…", typed while the menu is open; `selection` indexes `shown`.
  var filter = ""
  /// The app a paste goes to, which the card names ("Paste to Rex"), so the filter matches it.
  var pasteTarget: String?

  var shown: [MenuAction] {
    let typed = filter.trimmingCharacters(in: .whitespaces)
    return typed.isEmpty
      ? items
      : items.filter {
        Ripcord.title(of: $0.action, else: $0.title, pasteTarget).localizedStandardContains(typed)
      }
  }
}

/// Create Quicklink's form: what's typed, and the Quicklink being edited, if one is.
struct QuicklinkDraft {
  var link = ""
  var name = ""
  var keyword = ""
  /// Where the Quicklink being edited is, and its name then; nil for a new one.
  var original: (index: Int, name: String)?
  /// Opened from Search Quicklinks, where Esc goes back to.
  var fromList = false
}

/// What the launcher asks of the notes window.
enum NotesRequest {
  /// Ripcord Notes: shows the window on the last note, or hides it.
  case toggle
  case create
  case open(URL)
  /// Search Notes moved this note to the Trash: the window lets go of it. `trashed` is where it
  /// went there, for Undo.
  case deleted(URL, trashed: URL?)
}

/// What the panel lists: apps and commands, or one command's own list.
enum LauncherMode: CaseIterable {
  case root, clipboard, snippets, snippetForm
  case emoji, scriptOutput, notes, quicklinks, quicklinkForm, scriptCommands
  case runningApps
  /// Clipboard History's Edit: an entry's text, in a form.
  case clipForm
  case files
  /// Search in Files: `in` and Space at the root, files by the text inside them.
  case filesContent
  /// `ripcord pick`: lines handed in, one to choose.
  case pick
  /// An extension's `list` command.
  case extensionList
  /// A form an extension's command answered.
  case extensionForm
  /// An extension's `run` command's picture, up while the command runs.
  case extensionImage
  /// An extension's `calendar` command: the calendar, the days picked answered by it.
  case extensionCalendar
  /// The Store's list, and one extension's details.
  case store, storeDetail

  /// The calendar is what shows.
  var isCalendar: Bool { self == .extensionCalendar }

  /// A form, with no query or rows: the footer names it, and ⌘↵ saves it.
  var isForm: Bool {
    [.snippetForm, .quicklinkForm, .extensionForm, .clipForm].contains(self)
  }

  /// The command whose list this is; nil for the root search.
  var command: BuiltinCommand? {
    switch self {
    case .root: nil
    case .clipboard, .clipForm: .clipboardHistory
    case .snippets: .searchSnippets
    case .snippetForm: .createSnippet
    case .quicklinks: .searchQuicklinks
    case .quicklinkForm: .createQuicklink
    case .scriptCommands: .searchScriptCommands
    case .runningApps: .runningApplications
    case .files, .filesContent: .searchFiles
    case .emoji: .searchEmoji
    case .scriptOutput: nil
    case .notes: .searchNotes
    case .pick, .extensionList, .extensionForm, .extensionImage, .extensionCalendar: nil
    case .store, .storeDetail: .store
    }
  }
}

/// An extension's list's own words: the search field's, the heading and the line for no rows,
/// and the line for none that match. `isEmpty`, its command answered no rows at all: nothing
/// typed is what hides them, so it says the former whatever is.
typealias ExtensionTexts = (
  placeholder: String?, emptyTitle: String?, empty: String?, noMatch: String?, isEmpty: Bool
)

@MainActor
@Observable
final class LauncherModel {
  var mode = LauncherMode.root {
    didSet {
      // An extension's list left any way while its command still runs: the command is stopped,
      // so what it holds, as Clean Keyboard's lock, never outlives its screen.
      if oldValue == .extensionList, mode != .extensionList {
        extensionRunning = nil
        isAwaitingExtension = false
      }
      // An extension's calendar left any way: what it asked last isn't waited for.
      if oldValue == .extensionCalendar, mode != .extensionCalendar { calendarAsk = nil }
      // The picture's screen left any way, before its command answered: the command is stopped.
      guard oldValue == .extensionImage, mode != .extensionImage else { return }
      extensionImage?.cancel.cancel()
      extensionImage = nil
    }
  }
  /// Search Emoji & Symbols' grid width.
  var emojiColumns = 8
  /// The history the clipboard rows were built from, for the preview of the selected one.
  var clipboard: ClipboardHistory?
  /// Clipboard History's type filter; nil lists every type.
  var clipType: ClipType?
  /// The backdrop shader's renderer; nil while it's off, so nothing is drawn or kept.
  var backdrop: BackdropRenderer?
  /// The app a paste lands in: the one in front when the panel opened, as it never activates.
  var pasteTarget: String?
  /// Where that app is, for its icon.
  var pasteApp: URL?
  /// `ripcord pick --placeholder`, shown in the search field.
  var pickPlaceholder: String?
  /// The open extension's title, for the search field's "Search …".
  var extensionTitle: String?
  /// Its list's own words: the search field's, and for no rows and none that match.
  var extensionTexts: ExtensionTexts = (nil, nil, nil, nil, false)
  /// What stops the command that answered into the open extension's list and still runs, as
  /// Clean Keyboard's does while it counts down. Replaced or cleared, that command is stopped.
  var extensionRunning: ExtensionRunner.Cancel? {
    didSet { if oldValue !== extensionRunning { oldValue?.cancel() } }
  }
  /// The open list's command hasn't answered yet, the first time since Ripcord started: no rows
  /// aren't a list with none (#404).
  var isAwaitingExtension = false
  /// The extension's command whose list or form is open, for the footer to name with its icon.
  var extensionCommand: (title: String, icon: URL?)?
  /// A `run` command's picture while it's shown, and what stops the command it waits on.
  var extensionImage: (image: NSImage, cancel: ExtensionRunner.Cancel)?
  /// The form an extension's command answered, while it's open or kept to come back to.
  var extensionForm: ExtensionForm?
  /// What its fields hold, by name.
  var extensionFormValues: [String: String] = [:]
  /// What its command said is wrong with fields, by name, shown under them.
  var extensionFormErrors: [String: String] = [:]
  /// The field to focus, by name, for the view to take and clear.
  var extensionFormFocusRequest: String?
  /// The calendar: the days picked and the month shown.
  var dates = DateSelection()
  /// What stops the command an extension's calendar asked last, while it hasn't answered.
  /// Replaced or cleared, that command is stopped.
  var calendarAsk: ExtensionRunner.Cancel? {
    didSet { if oldValue !== calendarAsk { oldValue?.cancel() } }
  }
  var query = ""
  var sections: [SearchSection] = []
  var selection = 0
  /// Bumped as the panel starts over, so the list goes back to its top even when the first row
  /// was already selected and a wheel had scrolled it down.
  var startOverRequest = 0
  var menu: OpenMenu?
  /// A question asked over the panel before something that can't be undone.
  var confirmation: Confirmation?
  var storeStatus = StoreStatus.loading
  var storeDetail: StoreDetail?
  var configureEditor: ConfigureEditor?
  /// Each row's hotkey by `SearchResult.itemKey`, shown on the selected row as Raycast does.
  var hotkeys: [String: String] = [:]
  /// Bumped when the settings change, so the list is built afresh: the lazy stack kept drawing
  /// a row whose ID stayed the same with its old alias.
  var settingsVersion = 0
  /// Bumped to remount the search field, which takes focus back as it appears.
  var searchFieldID = 0
  /// The config's snippets, for the preview of the selected one.
  var snippets: [Snippet] = []
  /// What Create Snippet's form holds; `editing` is the snippet's index when it's an edit.
  var draft = Snippet(name: "", text: "")
  var editing: Int?
  /// The snippet as it was when the edit began, so a save never overwrites another one that
  /// took its place in the file meanwhile, even after the panel hid and the config was re-read.
  var editingOriginal: Snippet?
  var isPickingIcon = false
  /// The snippet the form was opened on from Search Snippets (edit or duplicate), selected again
  /// when it goes back there; nil for Create Snippet.
  var formSource: Int?
  /// Search Snippets' tag filter; nil lists every snippet.
  var snippetTag: String?
  /// The Tags field as typed; split into tags when saved, so a half-typed ", " stays put.
  var tagsText = ""
  /// Search Emoji & Symbols' categories, and the one picked; nil shows them all.
  var emojiGroups: [String] = []
  var emojiCategory: Int?
  /// The Store's categories, those its index has, and what its filter picked; nil lists all.
  var storeCategories: [String] = []
  var storeFilter: Store.Filter?
  /// A fullOutput Script Command's title and output; nil output while it runs.
  var scriptOutput: (title: String, output: String?, failed: Bool) = ("", nil, false)
  /// A compact Script Command's last line, shown over the footer for a moment.
  var toast: (text: String, failed: Bool)?
  /// Each script's arguments by path, for the fields beside the search bar.
  var scriptArguments: [String: [ScriptCommand.Argument]] = [:]
  /// What's in those fields, by script path. What's typed goes as the panel hides or the command
  /// runs, passwords too; a dropdown's choice stays for next time, as Raycast's.
  var argumentValues: [String: [String]] = [:]
  /// The argument field to focus, for the view to take and clear.
  var argumentFocusRequest: Int?
  /// An argument field has had the focus since the search field last took it.
  var isEditingArgument = false
  /// The argument dropdown that has the keys. It isn't a control that takes the focus: the
  /// panel hands it keys, as it does an open ⌘K menu's filter.
  var argumentDropdown: Int?
  /// That dropdown's open list, as Raycast's: what's typed to filter it, and the highlight.
  var argumentMenu: (filter: String, highlight: Int)?
  /// A form dropdown's open list.
  var formMenu: FormMenu?
  /// The filters showing at the search bar's end, counted since one list's can appear before
  /// the last one's has gone, and ⌘P's ask to open or close it.
  var filterMenus = 0
  var filterMenuToggle = 0
  /// The search field, taken back from an argument field, selects what it holds.
  var searchSelectsAll = false

  /// The open dropdown's choices as (value, title): none ("-") and every choice, or those a
  /// word of which starts with what's typed.
  var argumentChoices: [(value: String, title: String)] {
    guard let index = argumentDropdown, let menu = argumentMenu, let path = argumentScript,
      let arguments = scriptArguments[path], arguments.indices.contains(index),
      let options = arguments[index].data
    else { return [] }
    let matched = ArgumentFieldNavigation.matches(menu.filter, in: options.map(\.title))
      .map { (value: options[$0].value, title: options[$0].title) }
    return menu.filter.isEmpty ? [(value: "", title: "-")] + matched : matched
  }
  /// The selected row's key in `scriptArguments` when it takes arguments: a script's path, or
  /// a command's settings key.
  var argumentScript: String? {
    switch selected?.action {
    case .runScript(let path)?: scriptArguments[path]?.isEmpty == false ? path : nil
    case .run(let command)?: scriptArguments[command.settingsKey] != nil ? command.settingsKey : nil
    case .openExtension(let key)?: scriptArguments[key]?.isEmpty == false ? key : nil
    default: nil
    }
  }
  var quicklinkDraft = QuicklinkDraft()
  /// The Clipboard History entry Edit is on, and its text as typed.
  var clipEditID: UUID?
  var clipText = ""
  /// The list a Save as form came from (Clipboard History's Save as Snippet or Save as Quicklink,
  /// Search Emoji's Save as Snippet): Esc goes back to it, as it was searched, keeping no draft.
  var returnsTo: LauncherMode?
  var returnQuery = ""
  /// Create Snippet's and Create Quicklink's own drafts, set aside while a Save as form or
  /// Duplicate Quicklink uses theirs, and put back however it's left.
  var setAside: (snippet: Snippet, tags: String, quicklink: QuicklinkDraft)?

  /// The command the footer names: an edit's form is the list's, where it came from.
  var footerCommand: BuiltinCommand? {
    switch mode {
    case .quicklinkForm where quicklinkDraft.original != nil: .searchQuicklinks
    case .snippetForm where editing != nil: .searchSnippets
    default: mode.command
    }
  }

  /// Every row in display order; `selection` indexes into this.
  var results: [SearchResult] { sections.flatMap(\.results) }
  var selected: SearchResult? { results.indices.contains(selection) ? results[selection] : nil }
}

enum SearchCommand {
  case up, down, left, right, submit, cancel, back
  /// Tab in the search field: on to the selected command's first argument field.
  case nextField
  /// ⇧Tab in the search field: back to its last argument field.
  case previousField
  /// Tab or ⇧Tab in the argument field at this index.
  case moveArgument(from: Int, back: Bool)
  /// A click on the argument dropdown at this index: its list opens, or closes.
  case toggleArgumentMenu(Int)
  /// A click on a choice in the open dropdown's list, by its place in `argumentChoices`.
  case chooseArgument(Int)
  /// A click outside the open dropdown's list.
  case closeArgumentMenu
  case filterCategory(Int?)
  case activate(String)
  case toggleMenu(root: Bool)
  case filterTag(String?)
  case filterClipType(ClipType?)
  case filterStore(Store.Filter?)
  case runMenuItem(Int)
  case selectMenuItem(Int)
  case editAlias(String)
  /// A click on a double tap's key in Set Hotkey…: on to its next side.
  case cycleHotkeySide
  /// A click on the calendar's day, with ⌘ or ⇧ held.
  case pickDay(Date, command: Bool, shift: Bool)
  /// The calendar's header arrows: the month before or after.
  case showMonth(Int)
}

/// A panel that takes keys without activating Ripcord, so the previous app stays frontmost.
final class LauncherPanel: NSPanel {
  var keyEquivalentHandler: ((NSEvent) -> Bool)?
  /// Sees Esc before the focused field; true when it handled it. A text editor would otherwise
  /// take Esc to show word completions.
  var escapeHandler: (() -> Bool)?
  /// Sees typing before the focused field; true when it took the key, as an open menu's
  /// "Search for actions…" does.
  var typingHandler: ((NSEvent) -> Bool)?

  override var canBecomeKey: Bool { true }

  override func sendEvent(_ event: NSEvent) {
    if event.type == .keyDown, typingHandler?(event) == true { return }
    if event.type == .keyDown, event.keyCode == UInt16(kVK_Escape),
      // Esc first cancels Japanese input that's still being composed.
      (firstResponder as? NSTextView)?.hasMarkedText() != true,
      escapeHandler?() == true
    {
      return
    }
    super.sendEvent(event)
  }

  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    keyEquivalentHandler?(event) == true || super.performKeyEquivalent(with: event)
  }
}

@MainActor
final class LauncherController: NSObject, NSWindowDelegate {
  static let size = NSSize(width: 750, height: 474)
  static let fieldHeight: CGFloat = 56
  static let rowHeight: CGFloat = 38
  static let footerHeight: CGFloat = 52
  /// How far up from the panel's bottom what scrolls under the footer fades out.
  static let footerFade = footerHeight + 16
  private static let positionKey = "panelTopLeft"

  var quicklinks: [Quicklink] = [] {
    didSet {
      guard quicklinks != oldValue else { return }
      model.hotkeys = SearchResult.hotkeys(items: items, quicklinks: quicklinks)
      model.settingsVersion += 1
      update(model.query)
    }
  }
  var items: [String: ItemSettings] = [:] {
    didSet {
      guard items != oldValue else { return }
      model.hotkeys = SearchResult.hotkeys(items: items, quicklinks: quicklinks)
      model.settingsVersion += 1
      clipboard.isEnabled = items[BuiltinCommand.clipboardHistory.settingsKey]?.isEnabled ?? true
      stopBackgroundsTurnedOff()
      update(model.query)
    }
  }
  /// Folders holding Raycast Script Commands, from the config.
  var scriptFolders: [String] = [] {
    didSet { if scriptFolders != oldValue { rescanScripts() } }
  }
  /// The Script Commands in `scriptFolders`, read again each time the panel shows.
  private var scripts: [ScriptCommand] = []
  /// Installed extensions' commands, their manifests read again each time the panel shows.
  private var extensions: [ExtensionCommand] = []
  /// The Store's index, read each time it opens, and the versions installed, by name.
  private var storeEntries: [Store.Entry] = [] {
    didSet { model.storeCategories = Store.categories(of: storeEntries) }
  }
  private var storeInstalled: [String: String] = [:]
  /// The extensions the Store is installing now, by name.
  private var installing: Set<String> = []
  /// What was typed in the Store's list, put back on leaving an extension's details.
  private var storeQuery = ""
  /// The Store's icons, fetched with its index, as panel rows draw only files.
  private static let storeIcons = URL.cachesDirectory.appending(
    path: "io.github.meltin.ripcord/store-icons", directoryHint: .isDirectory)
  /// The index as last fetched, beside the icons: what the Store lists as it opens.
  private static let storeIndex = URL.cachesDirectory.appending(
    path: "io.github.meltin.ripcord/store-index.json")
  /// Each extension's preferences as set in Settings, by extension name; unset ones run with
  /// their defaults.
  var extensionPreferences: [String: [String: String]] = [:] {
    // A dropdown that lists an option's folders follows them.
    didSet { if extensionPreferences != oldValue { refreshExtensionArguments() } }
  }
  /// Each `list` command's list as it last answered, by its settings key, until Ripcord quits.
  private var lastLists: [String: ExtensionList] = [:]
  /// The extension command whose list is open, what it answered, and for what typed: "" but
  /// for a live command, which is asked again as that changes.
  private var openExtension: (command: ExtensionCommand, list: ExtensionList, query: String)? {
    didSet {
      let list = openExtension?.list
      keepList()
      // A live command's rows answer what's typed, so none of them is still no match for it.
      let isEmpty =
        openExtension?.command.command.live != true
        && list?.sections.allSatisfy(\.items.isEmpty) == true
      model.extensionTexts = (
        list?.placeholder, list?.emptyTitle, list?.empty, list?.noMatch, isEmpty
      )
    }
  }
  /// The extension command whose calendar is open, its last answer, which days that and the
  /// asking are for, and whether its failing was said since it last answered.
  private var shownCalendar:
    (command: ExtensionCommand, list: ExtensionList?, ask: CalendarAsk, saidFailure: Bool)?
  /// What the open form held as its command answered it, to tell a draft from what it was
  /// filled with; nil for one filled from a draft, which stays one.
  private var formOpening: [String: String]?
  /// The command whose form is open, and for one a row's action opened, what its list was
  /// searched for and the row, to go back to.
  private var openForm: (command: ExtensionCommand, list: (query: String, row: String?)?)?
  /// Search Files' Spotlight query, kept while its list is open.
  private let fileSearch = FileSearch()
  private let runningApps = RunningApps()
  /// Which toast is showing, so an older one doesn't clear a newer.
  private var scriptRun = 0
  /// The fullOutput run the output view waits for, so an earlier one's result never shows there.
  private var outputRun = 0
  /// The script whose confirmation is up: answering it runs the script this once.
  private var confirmedScript: String?
  /// The root search's Favorites, by item key.
  var favorites: [String] = [] {
    didSet {
      guard favorites != oldValue else { return }
      model.settingsVersion += 1
      update(model.query)
    }
  }
  var snippets: [Snippet] = [] {
    didSet {
      model.snippets = snippets
      guard snippets != oldValue else { return }
      // A snippet edited in place keeps its row's ID; see LauncherModel.settingsVersion.
      model.settingsVersion += 1
      if model.mode == .snippets { refreshRows() }
    }
  }
  /// Saves a change to the config's snippets; false when the file couldn't be written.
  /// `change` gets the list as the file holds it now and returns the new one, or nil to refuse.
  var editSnippets: (_ change: ([Snippet]) -> [Snippet]?) -> Bool = { _ in false }
  /// Changes the settings file through the settings window's model, as its rows do.
  var editSettings: (_ change: (SettingsModel) -> Void) -> Bool = { _ in false }
  /// The input source selected while the panel is open, by TIS ID; nil leaves it alone.
  var inputSource: String?
  /// What the panel switched away from, put back when it closes.
  private var previousInputSource: TISInputSource?
  var onOpenSettings: () -> Void = {}
  var onCheckForUpdates: () -> Void = {}
  /// Settings at the page for the command with this settings key.
  var onConfigure: (_ settingsKey: String) -> Void = { _ in }
  /// The settings window's model, whose hotkey checks Set Hotkey… records through.
  weak var settings: SettingsModel?
  private var hotkeyMonitor: Any?
  /// Shows why something couldn't be done, as a System Action that lacks a permission.
  var onError: (String) -> Void = { _ in NSSound.beep() }
  /// Export Snippets and Import Snippets, which need file dialogs and the config.
  var onExportSnippets: () -> Void = {}
  /// Extensions' background commands, pinned in the root search while they run.
  let backgrounds = BackgroundCommands()
  private var backgroundShown: [SearchResult] = []
  /// The open panel redraws their rows when they read differently, as a countdown does.
  func redrawBackgrounds() {
    let shown = Search.backgroundRows(backgrounds.statuses)
    guard shown != backgroundShown else { return }
    backgroundShown = shown
    redrawRootSearch()
  }

  private func isOn(_ command: ExtensionCommand) -> Bool {
    items[command.settingsKey]?.isEnabled != false
      && items[ExtensionCommand.settingsKey(of: command.manifest)]?.isEnabled != false
  }

  /// A background command turned off, by itself or with its extension, or gone, is stopped.
  private func stopBackgroundsTurnedOff() {
    for key in backgrounds.keys
    where !extensions.contains(where: { $0.settingsKey == key && isOn($0) }) {
      backgrounds.stop(key)
    }
  }

  /// At launch, once the settings are read: what ran as Ripcord last went starts again, unless
  /// the Mac restarted since.
  func resumeBackgrounds() {
    // Read now, ahead of the panel's first show: what's turned off is told by these.
    rescanScripts()
    backgrounds.resume(
      extensions, isOn: isOn,
      launches: { $0.startsAtLaunch(preferences: extensionPreferences[$0.manifest.name] ?? [:]) },
      preferences: extensionPreferences)
  }

  /// What a `run` command's answer, or a `run` action's, asks of a background command of its
  /// extension, done once the answer is read. When the answer has its own line to show (`said`),
  /// neither "Stopped …" nor the line the started process says first is shown.
  private func perform(_ ask: ExtensionBackgroundAsk?, of command: ExtensionCommand, said: Bool) {
    guard let ask else { return }
    let key = { (name: String) in "extension:\(command.manifest.name)/\(name)" }
    if let name = ask.stop {
      // One that isn't on has nothing to stop.
      guard let status = backgrounds.statuses.first(where: { $0.key == key(name) }) else { return }
      backgrounds.stop(key(name))
      if !said { HUD.show("Stopped \(status.command)", .off) }
    } else if let name = ask.start,
      let target = extensions.first(where: {
        $0.settingsKey == key(name) && $0.command.mode == "background"
      }), isOn(target)
    {
      backgrounds.start(
        target, arguments: ask.arguments ?? [:],
        preferences: extensionPreferences[target.manifest.name] ?? [:], quiet: said)
    }
  }
  /// Where the root search pins the rows of background commands.
  var pinnedRows = PinnedRows.aboveFavorites {
    didSet { if pinnedRows != oldValue { redrawRootSearch() } }
  }
  /// The empty query's rows again, if the panel shows them.
  private func redrawRootSearch() {
    guard panel.isVisible, model.mode == .root, model.query.isEmpty else { return }
    refreshRows(selecting: model.selected?.id)
  }
  /// The emoji skin tone, for Settings, which shows and sets it: 1 lightest to 5 darkest.
  var emojiSkinTone: Int? { emojiHistory.skinTone }
  func setEmojiSkinTone(_ tone: Int?) {
    do { try emojiHistory.setSkinTone(tone) } catch { onError(error.localizedDescription) }
    if model.mode == .emoji { refreshRows(selecting: model.selected?.id) }
  }
  var onImportSnippets: () -> Void = {}
  var onImportQuicklinks: () -> Void = {}
  /// Empty Trash's and the Quit Alls' warnings and excluded apps, from the settings.
  var systemActionSettings = SystemActionSettings()
  /// Show Warning Before Deleting Snippets, and Quicklinks, from the settings.
  var warnsBeforeDeletingSnippets = true
  var warnsBeforeDeletingQuicklinks = true
  var onExportQuicklinks: () -> Void = {}
  var isVisible: Bool { panel.isVisible }

  private let model = LauncherModel()
  private let panel = LauncherPanel(
    contentRect: NSRect(origin: .zero, size: size),
    styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
  private var apps: [AppEntry] = []
  private var isPlacing = false
  private let clipboard = ClipboardMonitor(
    directory: URL.applicationSupportDirectory.appending(path: "Ripcord/Clipboard"))
  /// What's opened from the root search, for its Suggestions.
  private var rankingStore = RankingStore(
    fileURL: URL.applicationSupportDirectory.appending(path: "Ripcord/ranking.json"))
  /// The root search with nothing typed, kept while nothing it lists from changes.
  private var rootSearch = Search.RootCache()
  /// One dollar in other currencies, for "$17": kept from the last fetch, read on first use.
  private var dollarRates: Calculator.DollarRates?
  /// When they were last asked for, from the kept file's date at first.
  private var dollarRatesAsked: Date?
  private var fetchingDollarRates = false
  private static let dollarRatesFile = URL.cachesDirectory.appending(
    path: "io.github.meltin.ripcord/dollar-rates.json")
  /// Forms left unfinished, listed under Drafts in the root search.
  private var draftStore = DraftStore(
    fileURL: URL.applicationSupportDirectory.appending(path: "Ripcord/drafts.json"))
  /// Search Emoji & Symbols' list, read from the app's resources the first time it opens.
  private var emojiCatalog: EmojiCatalog?
  private var emojiHistory = EmojiHistory(
    fileURL: URL.applicationSupportDirectory.appending(path: "Ripcord/emoji.json"))
  /// Search Emoji & Symbols' grid: rows of this many.
  /// Search Emoji & Symbols' columns and Return, from the settings.
  var emojiSettings = EmojiSettings() {
    didSet {
      model.emojiColumns = emojiSettings.columns
      if model.mode == .emoji { refreshRows(selecting: model.selected?.id) }
    }
  }
  /// The notes folder, and its notes as Search Notes last read them.
  private let noteStore = NoteStore(folder: NoteStore.userFolder)
  private var notes: [Note] = []
  /// Hands the notes window what it's asked to do.
  var onNotes: (NotesRequest) -> Void = { _ in }
  /// Opened straight into a command by its hotkey, so Esc closes the panel instead of going
  /// back to the root search.
  private var closesOnCancel = false

  override init() {
    super.init()
    panel.isFloatingPanel = true
    panel.level = .floating
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    panel.backgroundColor = .clear
    panel.isOpaque = false
    panel.hasShadow = true
    panel.hidesOnDeactivate = false
    panel.isMovableByWindowBackground = true
    panel.delegate = self
    panel.keyEquivalentHandler = { [weak self] in self?.handleKeyEquivalent($0) ?? false }
    panel.typingHandler = { [weak self] event in
      guard let self else { return false }
      guard model.confirmation == nil else { return answerQuestion(event) }
      return typeIntoMenu(event) || typeIntoFilter(event) || typeIntoArgumentDropdown(event)
        || spaceAfterAlias(event)
        || spaceMarksDay(event) || switchFileSearch(event)
    }
    panel.escapeHandler = { [weak self] in
      // Only the form: the search field turns Esc into .cancel itself.
      // The output view has no field either, nor has an extension's picture, and an argument
      // field acts as the search field.
      guard let self,
        model.mode.isForm || model.mode == .scriptOutput || model.mode == .extensionImage
          || model.isEditingArgument
      else { return false }
      // As Raycast's: what's typed in an open dropdown's list goes first, then the list, then
      // the keys go back to the search field. The panel stays.
      // A form dropdown's list closes before its form does.
      if model.formMenu != nil {
        model.formMenu = nil
        return true
      }
      if let menu = model.argumentMenu {
        if menu.filter.isEmpty {
          model.argumentMenu = nil
        } else {
          model.argumentMenu = (filter: "", highlight: 0)
        }
        return true
      }
      // Only with nothing over the fields: an open ⌘K menu or card takes Esc first.
      if model.isEditingArgument, !model.mode.isForm, model.menu == nil,
        model.configureEditor == nil, model.confirmation == nil
      {
        focusArgument(nil)
        return true
      }
      // An open icon list closes first, as a menu does.
      if model.isPickingIcon {
        model.isPickingIcon = false
      } else {
        handle(.cancel)
      }
      return true
    }

    let glass = NSGlassEffectView()
    glass.cornerRadius = 22
    // A gray over the glass, as see-through as Raycast's panel: bare glass turns muddy over dark
    // or busy windows, and a glass tint comes out white. Measured on screen against Raycast: Light
    // matches over white and dark windows; Dark over dark windows only, as the dark glass is
    // brighter than Raycast and a gray over it can't match both.
    let background = NSColor(name: nil) { appearance in
      appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        ? NSColor(srgbRed: 0.031, green: 0.051, blue: 0.049, alpha: 0.70)
        : NSColor(srgbRed: 0.902, green: 0.918, blue: 0.918, alpha: 0.52)
    }
    glass.contentView = NSHostingView(
      rootView: ZStack {
        Color(nsColor: background)
        // Over the gray and under the text, as dupin and Ghostty draw theirs.
        PanelBackdrop(model: model)
        SearchView(
          model: model,
          onQueryChange: { [weak self] in self?.update($0) },
          onCommand: { [weak self] in self?.handle($0) })
      })
    panel.contentView = glass

    clipboard.onChange = { [weak self] in
      guard let self, model.mode == .clipboard else { return }
      refreshRows(selecting: model.selected?.id)
    }
    clipboard.start()
  }

  /// A command the panel hid in the middle of, as when the user clicked another app or pressed
  /// the hotkey, reopened as it was by the launcher hotkey for a while: Raycast's Pop to Root
  /// Search, whose default is 90 seconds.
  private var leftOpen: (mode: LauncherMode, at: Date)?
  private static let popToRootAfter: TimeInterval = 90
  private let windows = WindowManager()
  /// Halves go ½ → ⅔ → ⅓ when used again, as config.json's cycleHalves says.
  var cycleHalves: Bool {
    get { windows.cycleHalves }
    set { windows.cycleHalves = newValue }
  }
  /// config.json's windowGap and screenGap.
  func setWindowGaps(window: Int, screen: Int) {
    windows.windowGap = CGFloat(window)
    windows.screenGap = CGFloat(screen)
  }
  /// The panel was opened by a hotkey just to ask a System Action's question.
  private var openedForQuestion = false

  /// Posted as the panel shows: the onboarding's last page ends on it.
  static let didShow = Notification.Name("RipcordPanelDidShow")

  func toggle() {
    panel.isVisible ? hide(keepingMode: true) : show(resuming: true)
  }

  func windowDidResignKey(_ notification: Notification) {
    // Not visible when orderOut itself resigned the key, after a finished action.
    if panel.isVisible { hide(keepingMode: true) }
  }

  private func show(_ mode: LauncherMode = .root, resuming: Bool = false) {
    let resumed = leftOpen.flatMap { left in
      resuming && Date.now.timeIntervalSince(left.at) < Self.popToRootAfter ? left.mode : nil
    }
    leftOpen = nil
    NotificationCenter.default.post(name: Self.didShow, object: nil)
    refreshApps()
    loadBackdrop()
    model.backdrop?.state.lastKeystroke = nil
    model.backdrop?.start()
    let front = NSWorkspace.shared.frontmostApplication
    model.pasteTarget = front?.localizedName
    model.pasteApp = front?.bundleURL
    // A script added or edited since shows up; only each file's head is read.
    rescanScripts()
    if let resumed {
      // The query, selection and any draft are as they were; only the rows are re-read.
      // Notes may have been written or changed in the window meanwhile.
      if resumed == .notes { notes = noteStore.list() }
      model.mode = resumed
      refreshRows(selecting: model.selected?.id)
    } else {
      // What was left open is dropped, filter included.
      model.snippetTag = nil
      model.clipType = nil
      model.emojiCategory = nil
      model.storeFilter = nil
      model.mode = mode
      update("")
      model.startOverRequest += 1
    }
    isPlacing = true
    panel.setFrameTopLeftPoint(savedTopLeft() ?? defaultTopLeft())
    isPlacing = false
    switchInputSource()
    panel.makeKeyAndOrderFront(nil)
    // An extension's calendar come back to: hiding stopped what it had asked.
    askCalendar()
  }

  private func switchInputSource() {
    // Already switched when show() runs again on a visible panel (a command's hotkey).
    guard previousInputSource == nil, let id = inputSource, let target = InputSource.enabled(id)
    else { return }
    let current = InputSource.current()
    guard InputSource.id(of: current) != id else { return }
    previousInputSource = current
    InputSource.select(target)
  }

  /// Taken and cleared: hide() runs again when hiding resigns the panel's key status.
  private func restoreInputSource() {
    guard let previous = previousInputSource else { return }
    previousInputSource = nil
    InputSource.select(previous)
  }

  /// Saves where the user dragged the panel; moves made by `show()` itself don't count.
  func windowDidMove(_ notification: Notification) {
    guard !isPlacing else { return }
    let frame = panel.frame
    UserDefaults.standard.set(
      NSStringFromPoint(NSPoint(x: frame.minX, y: frame.maxY)), forKey: Self.positionKey)
  }

  private func resetPosition() {
    UserDefaults.standard.removeObject(forKey: Self.positionKey)
    // From a hotkey with the panel hidden: open it at home so the reset can be seen.
    guard panel.isVisible else { return show() }
    let topLeft = defaultTopLeft()
    isPlacing = true
    // Animated setFrame returns once the move finishes, so windowDidMove stays ignored meanwhile.
    panel.setFrame(
      NSRect(
        x: topLeft.x, y: topLeft.y - Self.size.height, width: Self.size.width,
        height: Self.size.height),
      display: true, animate: true)
    isPlacing = false
    update("")
  }

  private func defaultTopLeft() -> NSPoint {
    let mouse = NSEvent.mouseLocation
    let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
    guard let visible = screen?.visibleFrame else { return .zero }
    return NSPoint(x: visible.midX - Self.size.width / 2, y: visible.maxY - visible.height * 0.15)
  }

  /// Nil when nothing is saved or the saved spot is off every screen (a display was unplugged).
  private func savedTopLeft() -> NSPoint? {
    guard let saved = UserDefaults.standard.string(forKey: Self.positionKey) else { return nil }
    let point = NSPointFromString(saved)
    let frame = NSRect(
      x: point.x, y: point.y - Self.size.height, width: Self.size.width, height: Self.size.height)
    return NSScreen.screens.contains { $0.visibleFrame.intersects(frame) } ? point : nil
  }

  /// `keepingMode` leaves a command's list or form as it is, to come back to (`leftOpen`).
  private func hide(keepingMode: Bool = false) {
    // A pick isn't come back to: hidden any way, it's cancelled. Nor is an extension's picture,
    // whose command is stopped, nor a list whose command still runs, stopped too: the next open
    // starts from the root.
    let keepingMode =
      keepingMode && model.mode != .pick && model.mode != .extensionImage
      && model.extensionRunning == nil
    model.extensionRunning = nil
    // A calendar's asking stops, and is done again for the same days when it's come back to:
    // its options may be changed meanwhile.
    model.calendarAsk = nil
    shownCalendar?.ask.stop()
    finishPick(nil)
    finishQuestion(false)
    model.backdrop?.stop()
    stashDraft()
    model.toast = nil
    // Spotlight stops looking; the list asks again when it's back.
    fileSearch.stop()
    // What's typed goes, passwords too; a dropdown's choice stays for next time, as Raycast's.
    for key in model.argumentValues.keys { forgetTyped(key) }
    model.argumentFocusRequest = nil
    model.argumentDropdown = nil
    model.argumentMenu = nil
    model.formMenu = nil
    confirmedScript = nil
    if model.isEditingArgument {
      // The search field takes the focus back for next time.
      model.isEditingArgument = false
      model.searchFieldID += 1
    }
    // A recording left running would keep every hotkey unregistered.
    closeEditor(backToMenu: false)
    // While the panel is still key: selected after it's hidden, an input method shows in the menu
    // but isn't attached to the app the focus goes back to, and its keys fall through.
    restoreInputSource()
    panel.orderOut(nil)
    // Out of sight, ahead of the next open, which would otherwise ask each app again.
    runningApps.reloadSoon()
    openedForQuestion = false
    model.menu = nil
    model.confirmation = nil
    // A kept form keeps its icon list too, so closing it doesn't move the caret to Name.
    if keepingMode, model.mode != .root {
      leftOpen = (model.mode, .now)
      return
    }
    model.isPickingIcon = false
    leftOpen = nil
    // A filter left on would hide snippets, clips or emoji the next time, unasked.
    model.snippetTag = nil
    model.clipType = nil
    model.emojiCategory = nil
    model.storeFilter = nil
    model.mode = .root
    update("")
  }

  private func refreshApps() {
    Task {
      let scanned = await Task.detached(priority: .userInitiated) { AppIndex.scan() }.value
      // Mostly the same apps: drawing the same rows again just after the panel opens would hold
      // up the first keystroke (#220).
      guard scanned != apps else { return }
      apps = scanned
      // Refresh the rows only: a ↓ or ⌘K pressed while the scan ran must survive it. A script
      // asking for an argument stays selected by ID when new apps land above it.
      refreshRows(selecting: model.argumentScript == nil ? nil : model.selected?.id)
    }
  }

  /// New rows for the same query. The selection follows the row `id` when it's still listed,
  /// since a pinned or newly copied clip reorders the rows; otherwise it keeps its place.
  private func refreshRows(selecting id: String? = nil) {
    model.sections = sections(for: model.query)
    model.selection =
      id.flatMap { id in model.results.firstIndex { $0.id == id } }
      ?? min(model.selection, max(model.results.count - 1, 0))
  }

  private func update(_ query: String) {
    // The backdrop's inputs: a keystroke just now, and how long the query is.
    if query != model.query { model.backdrop?.state.lastKeystroke = .now }
    model.backdrop?.state.queryLength = query.count
    model.query = query
    model.sections = sections(for: query)
    // Clipboard History starts on the latest copy, below the pinned entries, as Raycast's does.
    model.selection =
      model.mode == .clipboard ? model.results.firstIndex { !$0.isPinned } ?? 0 : 0
    model.menu = nil
    model.argumentMenu = nil
    // New rows from elsewhere (`ripcord open`) while a dropdown had the keys: they go back to the
    // search field, as no field would take them.
    if model.argumentDropdown != nil { focusArgument(nil) }
    // A question belongs to the rows it was asked over; once they change it goes too.
    model.confirmation = nil
    // A live command's rows answer something else than what's typed now: it's asked again.
    if model.mode == .extensionList, let open = openExtension, open.command.command.live == true,
      open.query != query
    {
      askList(open.command)
    }
  }

  /// Asks the open list's command for its list again, off the main thread, and shows it when it
  /// comes: a live command's for what's typed, each change of that asking by itself, with no
  /// wait before it, so an answer may come late or out of turn: one for what's no longer typed
  /// is dropped. A failure says nothing and leaves the rows, as a line per keystroke would bury
  /// the screen. `afterAction`, a row's action left the asking: the same row stays selected, and
  /// a failure is said when `saysFailure`.
  private func askList(
    _ command: ExtensionCommand, afterAction: Bool = false, saysFailure: Bool = false
  ) {
    // Only for a list on screen: asked with none, its command could start what only leaving
    // its screen stops.
    guard panel.isVisible, model.mode == .extensionList else { return }
    let query = command.query(for: model.query)
    let preferences = extensionPreferences[command.manifest.name] ?? [:]
    // One still running for this list is stopped first.
    model.extensionRunning = nil
    let cancel = ExtensionRunner.Cancel()
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let result = ExtensionRunner.list(
        command, query: query, preferences: preferences, path: ScriptRunner.loginPath,
        cancel: cancel
      ) { [weak self] list in
        DispatchQueue.main.async { [weak self] in
          // Stopped meanwhile: what it still wrote is dropped.
          guard let self, !cancel.isCancelled else { return }
          // Left meanwhile, or another command's list in its place: not this answer's to show,
          // and with no deadline any more its command isn't left running.
          guard model.mode == .extensionList, openExtension?.command == command,
            command.shows(answerFor: query, typed: model.query)
          else { return cancel.cancel() }
          keepRunning(cancel)
          openExtension = (command, list, query)
          // The row stays where it is, the first unless moved: what answers best is at the top.
          if afterAction { refreshRows(selecting: model.selected?.id) } else { refreshRows() }
        }
      }
      DispatchQueue.main.async { [weak self] in
        guard let self, !extensionEnded(cancel, command, result) else { return }
        if saysFailure, case .failure(let failure) = result, failure != .cancelled {
          HUD.show("\(command.manifest.title): \(failure.message)", .failed)
        }
      }
    }
  }

  /// `cancel`'s command has answered, which ends its deadline, and may run on. While its list is
  /// on screen it's the one that leaving stops, in the place of any before it; with no screen
  /// it's stopped now.
  private func keepRunning(_ cancel: ExtensionRunner.Cancel) {
    let isShown = panel.isVisible && model.mode == .extensionList
    model.isAwaitingExtension = false
    model.extensionRunning = isShown ? cancel : nil
    if !isShown { cancel.cancel() }
  }

  /// Keeps the open list as its command's last, for the next open to start from. As an action
  /// left it too: a row it removed doesn't flash back then. A live command's only as it answered
  /// nothing typed, which is what the next open shows. Not while its command still runs: an
  /// answer on the way to its last, as a countdown, isn't what to start from.
  private func keepList() {
    guard model.extensionRunning == nil, let open = openExtension,
      open.command.shows(answerFor: open.query, typed: "")
    else { return }
    lastLists[open.command.settingsKey] = open.list
  }

  /// `cancel`'s command is over, so nothing of it is left to stop. Ended well, the list it left
  /// is kept as its last; stopped midway or failed, what it showed last may not be one. Failed
  /// with its answers on screen, the last of them, as a countdown, isn't true any more, and
  /// asking again could start it over: the list is left as Esc leaves it and why is said, which
  /// is what true says.
  private func extensionEnded<Answer>(
    _ cancel: ExtensionRunner.Cancel, _ command: ExtensionCommand,
    _ result: Result<Answer, ExtensionRunner.Failure>
  ) -> Bool {
    let wasRunning = model.extensionRunning === cancel
    if wasRunning { model.extensionRunning = nil }
    guard case .failure(let failure) = result else {
      if openExtension?.command == command { keepList() }
      return false
    }
    // One asked in the awaited one's place, as a live command's for what's typed, that failed:
    // no answer is on its way any more.
    if failure != .cancelled { model.isAwaitingExtension = false }
    guard wasRunning, failure != .cancelled else { return false }
    if closesOnCancel { hide() } else { goBack() }
    HUD.show("\(command.manifest.title): \(failure.message)", .failed)
    return true
  }

  /// Whether `command`'s list as it answers nothing typed is the one open: fresh rows take the
  /// old ones' place. Not a live command's once something is typed, which it's asked for by
  /// itself.
  private func isOpen(_ command: ExtensionCommand) -> Bool {
    model.mode == .extensionList && openExtension?.command == command
      && command.shows(answerFor: "", typed: model.query)
  }

  /// Quitting: a command still running for its list goes with the app.
  func stopExtension() {
    model.extensionRunning = nil
    model.calendarAsk = nil
  }

  /// Opens an extension's `calendar` command: the calendar, today again each time, its command
  /// asked what the days picked come to.
  private func openCalendar(_ command: ExtensionCommand) {
    let isOpen =
      panel.isVisible && model.mode == .extensionCalendar && shownCalendar?.command == command
    if !isOpen {
      model.dates = DateSelection()
      shownCalendar = (command, nil, CalendarAsk(), false)
    }
    model.extensionCommand = (command.command.title, command.icon)
    open(.extensionCalendar)
    askCalendar()
  }

  /// Asks the open calendar's command what the days picked come to, off the main thread, once
  /// for each change of them: the cursor or the month moving alone asks nothing. The calendar
  /// never waits for it; the answer only fills the bar. One asked before and still running is
  /// stopped, and an answer for days no longer picked is dropped. A failure is said only where
  /// something waited for the answer: the first time, or an action.
  private func askCalendar() {
    // Not for a calendar its own hotkey just closed.
    guard panel.isVisible, model.mode == .extensionCalendar,
      let command = shownCalendar?.command
    else { return }
    let dates = model.dates.dates
    guard shownCalendar?.ask.ask(dates) == true else { return }
    let preferences = extensionPreferences[command.manifest.name] ?? [:]
    let cancel = ExtensionRunner.Cancel()
    model.calendarAsk = cancel
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let result = ExtensionRunner.list(
        command, query: "", dates: dates, preferences: preferences,
        path: ScriptRunner.loginPath, cancel: cancel)
      DispatchQueue.main.async { [weak self] in
        // Stopped meanwhile, as leaving or other days picked do: its answer is dropped.
        guard let self, !cancel.isCancelled, model.calendarAsk === cancel else { return }
        model.calendarAsk = nil
        switch result {
        case .success(let list):
          guard shownCalendar?.ask.answer(for: dates) == true else { return }
          let waiting = shownCalendar?.ask.waiting
          let before = model.selected
          shownCalendar?.list = list
          refreshRows()
          // ⌘K's actions were the answer before's.
          if model.selected != before { model.menu = nil }
          shownCalendar?.saidFailure = false
          // What waited runs now, or has nothing to run: either way it waits no more.
          guard let waiting, shownCalendar?.ask.act(waiting) == true else { return }
          guard let row = model.selected, row.actions.indices.contains(waiting) else {
            return NSSound.beep()
          }
          perform(row.actions[waiting].action)
        case .failure(let failure):
          // Once, not for every arrow after it.
          let waited =
            shownCalendar?.ask.waiting != nil
            || (shownCalendar?.list == nil && shownCalendar?.saidFailure == false)
          shownCalendar?.saidFailure = true
          // The answer before isn't for these days: the bar names the command again, and
          // whatever is picked next is asked afresh.
          shownCalendar?.list = nil
          shownCalendar?.ask = CalendarAsk()
          model.menu = nil
          refreshRows()
          if waited, failure != .cancelled {
            HUD.show("\(command.manifest.title): \(failure.message)", .failed)
          }
        }
      }
    }
  }

  /// Whether the action at `index` of the open calendar's answer runs now: only when that answer
  /// is for the days picked now. Otherwise it waits for the one that is, asked again if the
  /// last asking failed, and runs then.
  private func calendarActs(_ index: Int) -> Bool {
    askCalendar()
    return shownCalendar?.ask.act(index) ?? true
  }

  private func sections(for query: String) -> [SearchSection] {
    if model.mode == .clipboard {
      model.clipboard = clipboard.history
      return Search.clipboardSections(
        for: query, history: clipboard.history, type: model.clipType)
    }
    if model.mode == .store {
      // A category the index has no more lists nothing; drop it.
      if case .category(let category) = model.storeFilter,
        !model.storeCategories.contains(category)
      {
        model.storeFilter = nil
      }
      return Search.storeSections(
        for: query, entries: storeEntries, installed: storeInstalled, filter: model.storeFilter,
        icon: storeIcon)
    }
    if model.mode == .storeDetail, let detail = model.storeDetail {
      return [
        SearchSection(
          title: detail.entry.title,
          results: [
            Search.storeDetailRow(detail.entry, installed: detail.installed, icon: detail.icon)
          ])
      ]
    }
    if model.mode == .files || model.mode == .filesContent {
      let mode = model.mode
      // Inside files, nothing is listed until a word is typed, as dupin's.
      if mode == .filesContent, query.trimmingCharacters(in: .whitespaces).isEmpty {
        fileSearch.stop()
        return []
      }
      // Spotlight answers later; its results show when they come, the last ones until then.
      fileSearch.search(query, inside: mode == .filesContent) { [weak self] in
        guard let self, model.mode == mode else { return }
        refreshRows(selecting: model.selected?.id)
      }
      return Search.fileSections(for: query, files: fileSearch.results)
    }
    if model.mode == .runningApps {
      // As the root search names them; an app it never scanned by its own name and file name.
      let indexed = Dictionary(apps.map { ($0.settingsKey, $0) }) { first, _ in first }
      // Apps in the Dock, and menu bar apps the root search lists, as CodexBar: not the system's
      // helpers, nor Ripcord, which can't restart or quit itself from here.
      let running = runningApps.apps
        .compactMap { app -> AppEntry? in
          guard let url = app.bundleURL else { return nil }
          if let entry = indexed[app.bundleIdentifier ?? url.path] { return entry }
          guard app.activationPolicy == .regular else { return nil }
          let file = url.deletingPathExtension().lastPathComponent
          let names = app.localizedName.map { $0 == file ? [file] : [$0, file] } ?? [file]
          return AppEntry(url: url, names: names, bundleID: app.bundleIdentifier)
        }
        .sorted { $0.names[0].localizedStandardCompare($1.names[0]) == .orderedAscending }
      return Search.runningSections(
        for: query, running: running, scanned: Set(apps.map(\.settingsKey)), items: items,
        favorites: favorites)
    }
    if model.mode == .pick { return Search.pickSections(for: query, items: pickItems) }
    if model.mode == .quicklinks {
      return Search.quicklinkSections(for: query, quicklinks: quicklinks)
    }
    if model.mode == .scriptCommands {
      return Search.scriptCommandSections(for: query, scripts: scripts, items: items)
    }
    if model.mode == .extensionCalendar {
      // The answer's first item alone, the calendar's one row: its title in the bar, its
      // actions on Return and ⌘K. The one before stays until the next answers.
      guard let shown = shownCalendar, let list = shown.list,
        let item = list.sections.first?.items.first,
        let row = Search.extensionSections(for: "", list: list, command: shown.command)
          .flatMap(\.results)
          .first(where: { $0.id == "extension-item:\(shown.command.settingsKey):\(item.id)" })
      else { return [] }
      return [SearchSection(title: "Date", results: [row])]
    }
    if model.mode == .extensionList, let openExtension {
      return Search.extensionSections(
        for: query, list: openExtension.list, command: openExtension.command)
    }
    if model.mode == .notes { return Search.noteSections(for: query, notes: notes) }
    if model.mode == .emoji, let emojiCatalog {
      return Search.emojiSections(
        for: query, catalog: emojiCatalog, history: emojiHistory, category: model.emojiCategory,
        primaryAction: emojiSettings.primaryAction)
    }
    if model.mode == .snippets {
      // A tag no snippet carries any more lists nothing; drop it.
      if let tag = model.snippetTag,
        !snippets.contains(where: { !$0.text.isEmpty && $0.tags?.contains(tag) == true })
      {
        model.snippetTag = nil
      }
      return Search.snippetSections(for: query, snippets: snippets, tag: model.snippetTag)
    }
    // No rows behind the form, so ⌘K and row shortcuts have nothing to act on.
    if model.mode.isForm || model.mode == .scriptOutput || model.mode == .extensionImage {
      return []
    }
    if Calculator.dollars(query) != nil { refreshDollarRates() }
    // Menu bar apps too, as Raycast offers them Quit; not Ripcord, which Restart would wait inside.
    return rootSearch.sections(
      for: query, apps: apps, quicklinks: quicklinks, items: items,
      favorites: favorites, drafts: draftStore.drafts, scripts: scripts, extensions: extensions,
      background: backgrounds.statuses, pinnedRows: pinnedRows,
      runningKeys: runningApps.keys,
      ranking: rankingStore.ranking, dollarRates: dollarRates)
  }

  /// Reads the kept rates, and fetches them afresh once they're a minute old, one fetch at a
  /// time, so the card's are as fresh as Raycast's. Only the table is asked for, never the amount.
  private func refreshDollarRates() {
    let file = Self.dollarRatesFile
    if dollarRates == nil, dollarRatesAsked == nil,
      let data = try? Data(contentsOf: file),
      let kept = try? file.resourceValues(forKeys: [.contentModificationDateKey])
        .contentModificationDate
    {
      dollarRates = Calculator.DollarRates(coinbase: data, fetched: kept)
      dollarRatesAsked = kept
    }
    guard !fetchingDollarRates, dollarRatesAsked.map({ -$0.timeIntervalSinceNow > 60 }) ?? true
    else { return }
    fetchingDollarRates = true
    dollarRatesAsked = .now
    Task { [weak self] in
      let request = URLRequest(
        url: URL(string: "https://api.coinbase.com/v2/exchange-rates?currency=USD")!,
        cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
      let fetched = try? await URLSession.shared.data(for: request)
      guard let self else { return }
      fetchingDollarRates = false
      // Offline, the kept rates stay, their age shown; the next "$" a minute on asks again.
      guard let (data, response) = fetched,
        (response as? HTTPURLResponse)?.statusCode == 200,
        let rates = Calculator.DollarRates(coinbase: data, fetched: .now)
      else { return }
      Store.keep(data, at: file)
      dollarRates = rates
      // The card lands above the first row; it takes the selection from it, as it would have.
      if Calculator.dollars(model.query) != nil {
        refreshRows(selecting: model.selection == 0 ? "calculator" : model.selected?.id)
      }
    }
  }

  private func handle(_ command: SearchCommand) {
    // A question takes Return and Esc, and nothing else gets through while it's up.
    if let confirmation = model.confirmation {
      switch command {
      case .submit:
        // Only a fresh press: a Return held down from the menu that opened the question
        // mustn't answer it.
        guard NSApp.currentEvent.map({ $0.type == .keyDown && $0.isARepeat }) != true else {
          return
        }
        model.confirmation = nil
        // A question `ripcord ext` asked: its command does the rest. Any other card answered
        // means the one it waits on was put aside: that's a no.
        if let token = confirmation.questionToken {
          finishQuestion(questionWaiter?.token == token)
          if openedForQuestion { hide() }
          return
        }
        finishQuestion(false)
        // Answered yes: that script runs this once without asking again.
        if case .runScript(let path) = confirmation.action { confirmedScript = path }
        perform(confirmation.action)
      case .cancel, .back:
        model.confirmation = nil
        finishQuestion(false)
        confirmedScript = nil
        // A panel opened only to ask goes away with the question.
        if openedForQuestion { hide() }
      default: break
      }
      return
    }
    if let editor = model.configureEditor {
      switch command {
      case .editAlias(let text): model.configureEditor?.alias = text
      case .cycleHotkeySide: cycleHotkeySide(editor)
      case .submit where editor.kind == .alias:
        // Only a fresh press: Return held from the menu item that opened the card mustn't save.
        guard NSApp.currentEvent.map({ $0.type == .keyDown && $0.isARepeat }) != true else {
          return
        }
        saveAlias(editor)
      case .cancel: closeEditor(backToMenu: editor.kind == .hotkey)
      // A click outside the card.
      case .back: closeEditor(backToMenu: false)
      default: break
      }
      return
    }
    // A list's open filter takes the arrows, Return and Esc, as the ⌘K menu does.
    if let list = model.formMenu, list.id == FormMenu.filterID {
      switch command {
      case .up: model.formMenu?.highlight = max(list.highlight - 1, 0)
      case .down:
        model.formMenu?.highlight = min(list.highlight + 1, max(list.shown.count - 1, 0))
      case .submit:
        if list.shown.indices.contains(list.highlight) {
          list.pick(list.shown[list.highlight].value)
        }
      case .cancel:
        // Esc clears what's typed first, then closes, as Raycast's does.
        if list.filter.isEmpty {
          model.formMenu = nil
        } else {
          model.formMenu?.filter = ""
          model.formMenu?.highlight = 0
        }
      case .left, .right: break
      default:
        // Anything else is for the list behind: the filter closes first.
        model.formMenu = nil
        return handle(command)
      }
      return
    }
    // An open menu takes the arrows, Return and Esc.
    if let menu = model.menu {
      switch command {
      case .up:
        model.menu?.selection = max(menu.selection - 1, 0)
        return
      case .down:
        model.menu?.selection = min(menu.selection + 1, max(menu.shown.count - 1, 0))
        return
      case .submit:
        guard menu.shown.indices.contains(menu.selection) else { return NSSound.beep() }
        rank(fromMenu: menu.shown[menu.selection].action)
        return perform(menu.shown[menu.selection].action)
      case .cancel:
        // Esc clears what's typed first, then closes, as Raycast's does.
        if !menu.filter.isEmpty {
          model.menu?.filter = ""
          model.menu?.selection = 0
          return
        }
        model.menu = nil
        return
      // The grid behind the menu stays put; the menu acts on what's selected.
      case .left, .right: return
      default: break
      }
    }
    if model.mode.isForm, case .submit = command { return saveForm() }
    if model.mode.isCalendar, let moved = dateMove(command) {
      moved(&model.dates)
      // A click on a day while ⌘K is open: its actions were for the days picked before.
      model.menu = nil
      refreshRows()
      return askCalendar()
    }
    let count = model.results.count
    if model.mode == .emoji, let moved = gridSelection(after: command) {
      model.selection = moved
      return
    }
    switch command {
    case .up: model.selection = max(model.selection - 1, 0)
    case .down: model.selection = min(model.selection + 1, max(count - 1, 0))
    case .left, .right: break  // Only the emoji grid moves sideways, above.
    case .pickDay, .showMonth: break  // The calendar's, above.
    case .filterCategory(let category):
      model.emojiCategory = category
      update(model.query)
    case .submit:
      // An extension's calendar that hasn't answered yet: Return waits for its first action.
      // One whose answer for these days held nothing to run has nothing to wait for.
      if model.mode == .extensionCalendar, model.selected == nil {
        if calendarActs(0) { NSSound.beep() }
        return
      }
      guard let selected = model.selected else { return NSSound.beep() }
      // ⌥↵ and ⇧↵ reach here as Return; a row with an action for them runs it.
      let flags = NSApp.currentEvent?.modifierFlags ?? []
      let held = [(NSEvent.ModifierFlags.option, "⌥"), (.shift, "⇧")].filter {
        flags.contains($0.0)
      }.map(\.1).joined()
      let action = held.isEmpty ? nil : selected.actions.first { $0.shortcut == held + "↵" }
      // ⌥↵ and ⇧↵ run the row another way: a use too.
      rank(selected)
      perform(action?.action ?? selected.action)
    case .cancel:
      if model.mode == .clipForm { return leaveClipForm() }
      if let list = model.returnsTo, model.mode.isForm {
        putBackSetAside()
        model.mode = list
        return update(model.returnQuery)
      }
      // An edit always goes back to its list, even one its hotkey opened; so do the Store's
      // details.
      if model.mode == .snippetForm, model.formSource != nil { return goBack() }
      if model.mode == .storeDetail { return goBack() }
      if model.mode == .extensionForm, openForm?.list != nil { return goBack() }
      if model.mode == .quicklinkForm, model.quicklinkDraft.fromList { return goBack() }
      // Like Raycast: Esc leaves a command's list for the root search first; a pick is left.
      guard model.mode != .root, model.mode != .pick, !closesOnCancel else { return hide() }
      goBack()
    case .back:
      if model.mode == .pick { return hide() }
      goBack()
    case .nextField:
      // Not behind an open menu.
      guard model.menu == nil else { break }
      // A command without fields, whose Return opens its own list: Tab opens it, as Raycast's.
      if argumentFields.isEmpty, model.mode == .root, let row = model.selected, opensItsList(row) {
        return handle(.submit)
      }
      focusArgument(from: nil, back: false)
    case .previousField:
      if model.menu == nil { focusArgument(from: nil, back: true) }
    case .moveArgument(let index, let back):
      focusArgument(from: index, back: back)
    case .toggleArgumentMenu(let index):
      if model.argumentDropdown == index, model.argumentMenu != nil {
        model.argumentMenu = nil
      } else {
        focusArgument(index)
        openArgumentMenu(filter: "")
      }
    case .chooseArgument(let choice):
      chooseArgument(choice)
    case .closeArgumentMenu:
      model.argumentMenu = nil
    case .activate(let id):
      guard let row = model.results.first(where: { $0.id == id }) else { return }
      rank(row)
      perform(row.action)
    case .toggleMenu(let root): toggleMenu(root: root)
    case .filterClipType(let type):
      model.clipType = type
      refreshRows(selecting: nil)
    case .filterTag(let tag):
      model.snippetTag = tag
      update(model.query)
    case .filterStore(let filter):
      model.storeFilter = filter
      update(model.query)
    case .runMenuItem(let index):
      if let items = model.menu?.shown, items.indices.contains(index) {
        rank(fromMenu: items[index].action)
        perform(items[index].action)
      }
    case .selectMenuItem(let index): model.menu?.selection = index
    // Only while Set Alias… or Set Hotkey… is open, above.
    case .editAlias, .cycleHotkeySide: break
    }
  }

  private func rescanScripts() {
    extensions = ExtensionCommand.listed(
      ExtensionCommand.scan(ExtensionCommand.root(), data: ExtensionCommand.dataRoot()),
      appURL: ExtensionCommand.appURL)
    stopBackgroundsTurnedOff()
    // The login shell's PATH, read once, ahead of the first extension opened: up to 3 s.
    if !extensions.isEmpty {
      DispatchQueue.global(qos: .utility).async { _ = ScriptRunner.loginPath }
    }
    let home = NSHomeDirectory()
    scripts = ScriptCommand.scan(
      scriptFolders.map {
        URL(
          fileURLWithPath: ($0 as NSString).expandingTildeInPath,
          relativeTo: URL(fileURLWithPath: home))
      })
    // A folder listed twice gives its scripts twice.
    model.scriptArguments = Dictionary(
      scripts.map { ($0.url.path, $0.arguments) }, uniquingKeysWith: { first, _ in first })
    refreshExtensionArguments()
  }

  /// Each extension command's fields, with its options as they're set: a dropdown may list its
  /// folders.
  private func refreshExtensionArguments() {
    for command in extensions {
      let fields = command.fields(preferences: extensionPreferences[command.manifest.name] ?? [:])
      if !fields.isEmpty { model.scriptArguments[command.settingsKey] = fields }
    }
  }

  /// Asks before running a script that wants it, on the card System Actions ask on; its
  /// arguments stay typed meanwhile.
  private func askToRun(_ script: ScriptCommand) {
    if !panel.isVisible {
      show()
      openedForQuestion = true
    }
    model.menu = nil
    model.confirmation = Confirmation(
      icon: .script, title: "Run “\(script.title)”?",
      message: "This script asks to be confirmed before it runs.", confirmTitle: "Run Script",
      action: .runScript(script.url.path))
  }

  /// Shows the script's row with its empty field focused: like Raycast, it doesn't run with a
  /// required argument missing, whichever way it was started.
  private func askForArgument(_ index: Int, of script: ScriptCommand) {
    let path = script.url.path
    askForArgument(index, key: path, title: script.title, action: .runScript(path))
  }

  /// The row whose `action` takes its fields under `key`, found by typing `title`, with the field
  /// at `index` focused.
  private func askForArgument(
    _ index: Int, key: String, title: String, action: SearchResult.Action
  ) {
    if !(panel.isVisible && model.argumentScript == key) {
      if !panel.isVisible { show() } else if model.mode != .root { open(.root) }
      update(title)
      if let row = model.results.firstIndex(where: { $0.action == action }) {
        model.selection = row
      }
    }
    // Once the panel is key: shown just now, it would hand the focus back to the search field.
    // Only while the row is still there, or the request would wait for another command.
    DispatchQueue.main.async { [weak self] in
      guard let self, model.argumentScript == key else { return }
      // A dropdown too, which takes its keys at the panel.
      focusArgument(index)
    }
  }

  /// An extension's `run` command, with what its fields hold: the panel closes, and its answer,
  /// or why it failed, shows over the screen; text it answers to paste goes into the app you were
  /// in. A required field left empty opens to type in. One that names an `image` keeps the panel
  /// open on it until it answers, as Color Picker's Color Wheel keeps its wheel under the loupe;
  /// left before that, the command is stopped and what it still answers is dropped.
  private func runExtension(_ command: ExtensionCommand, alternate: Bool = false) {
    let key = command.settingsKey
    let (arguments, missing) = command.arguments(from: model.argumentValues[key] ?? [])
    if let missing {
      return askForArgument(
        missing, key: key, title: command.command.title,
        action: alternate ? .extensionAlternate(key) : .openExtension(key))
    }
    // Typed for this run, as a script's fields empty once it runs; a dropdown's choice stays.
    forgetTyped(key)
    let image = Self.image(of: command)
    let cancel = image == nil ? nil : ExtensionRunner.Cancel()
    if let image, let cancel {
      // Its hotkey again while its picture is up closes it.
      if model.mode == .extensionImage, panel.isVisible { return hide() }
      model.extensionImage = (image, cancel)
      model.extensionCommand = (command.command.title, command.icon)
      // Run from one of its fields, which goes with the search bar: Esc is the picture's at once.
      model.isEditingArgument = false
      open(.extensionImage, toggles: false)
    } else if panel.isVisible {
      hide()
    }
    if let line = command.command.running { HUD.show(line) }
    let title = command.manifest.title
    let preferences = extensionPreferences[command.manifest.name] ?? [:]
    DispatchQueue.global(qos: .userInitiated).async {
      let result = ExtensionRunner.run(
        command, arguments: arguments, preferences: preferences, alternate: alternate,
        path: ScriptRunner.loginPath, cancel: cancel)
      DispatchQueue.main.async {
        if let cancel {
          // Left meanwhile: it was stopped, and nothing it answered is copied or shown.
          guard self.model.extensionImage?.cancel === cancel else { return }
          // Closed before the answer is acted on, as the panel is for any run command: text to
          // paste goes into the app behind it.
          self.model.extensionImage = nil
          self.hide()
        }
        switch result {
        case .success(let answer):
          if let text = answer.copy { self.perform(.copy(text)) }
          // After a panel hidden just now has given the key back to the app being pasted into.
          if let text = answer.paste {
            self.clipboard.pasteSnippet(text, after: cancel == nil ? 0 : 0.05)
          }
          if let line = answer.hud {
            HUD.show(line, ExtensionList.Icon.hex(answer.color).map(HUD.Mark.swatch) ?? .none)
          }
          self.perform(answer.background, of: command, said: answer.hud != nil)
        case .failure(let failure): HUD.show("\(title): \(failure.message)", .failed)
        }
      }
    }
  }

  /// An extension's `background` command, with what its fields hold: the panel closes and its
  /// process starts, in the place of the one it has running. A required field left empty opens
  /// to type in.
  private func startBackground(_ command: ExtensionCommand) {
    let key = command.settingsKey
    let (arguments, missing) = command.arguments(from: model.argumentValues[key] ?? [])
    if let missing {
      return askForArgument(
        missing, key: key, title: command.command.title, action: .openExtension(key))
    }
    forgetTyped(key)
    if panel.isVisible { hide() }
    backgrounds.start(
      command, arguments: arguments,
      preferences: extensionPreferences[command.manifest.name] ?? [:])
  }

  /// The picture a `run` command names, when it's a file inside its folder that reads as one.
  /// A PNG's pixels are taken as 2x, whatever resolution it says: 600 across is drawn 300 wide.
  private static func image(of command: ExtensionCommand) -> NSImage? {
    guard let image = command.image.flatMap(NSImage.init(contentsOf:)),
      let pixels = image.representations.first, pixels.pixelsWide > 0, pixels.pixelsHigh > 0
    else { return nil }
    image.size = NSSize(
      width: CGFloat(pixels.pixelsWide) / 2, height: CGFloat(pixels.pixelsHigh) / 2)
    return image
  }

  /// The row's action that has still to answer, and whether a form's submit has.
  private var waitingAction: ExtensionRunner.Cancel?
  private var isSubmittingExtensionForm = false
  private var isRunningExtensionAction: Bool { waitingAction != nil || isSubmittingExtensionForm }

  /// A row's `run` action in an extension's open list: asked first when it has a question, then
  /// its command runs again with it, off the main thread. The panel stays, and shows the list
  /// that comes back, on the same row when it's still there; a failure leaves the list as it was.
  /// Each answer is shown as it comes, when the command writes more than one and runs on; one
  /// with nothing for the list's place has the list asked for again once the command is over.
  private func runExtension(action: ExtensionList.Action, of key: String, confirmed: Bool) {
    model.menu = nil
    guard model.mode == .extensionList, let command = openExtension?.command,
      command.settingsKey == key, let name = action.action
    else { return NSSound.beep() }
    // One at a time: a second Return before the answer would run it twice.
    guard !isRunningExtensionAction else { return NSSound.beep() }
    if let question = action.confirm, !confirmed {
      model.confirmation = Confirmation(
        icon: .file(command.icon), title: question, message: "", confirmTitle: action.title,
        action: .extensionRun(key, action, confirmed: true),
        isDestructive: action.style == "destructive")
      return
    }
    model.confirmation = nil
    // One still running for this list, as the list's own command may be, is stopped first.
    model.extensionRunning = nil
    let cancel = ExtensionRunner.Cancel()
    waitingAction = cancel
    let preferences = extensionPreferences[command.manifest.name] ?? [:]
    let query = command.query(for: model.query)
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let result = ExtensionRunner.act(
        command, action: name, data: action.data, preferences: preferences,
        path: ScriptRunner.loginPath, cancel: cancel
      ) { [weak self] answer in
        DispatchQueue.main.async { [weak self] in
          // Stopped meanwhile: what it still wrote is dropped.
          guard let self, !cancel.isCancelled else { return }
          // It has answered: the next action needn't wait for it to end, and stops it.
          if waitingAction === cancel { waitingAction = nil }
          if let line = answer.hud {
            HUD.show(line, ExtensionList.Icon.hex(answer.color).map(HUD.Mark.swatch) ?? .on)
          }
          perform(answer.background, of: command, said: answer.hud != nil)
          // Another command's list opened meanwhile isn't this one's to replace, and with no
          // deadline any more its command isn't left running.
          guard openExtension?.command == command else { return cancel.cancel() }
          keepRunning(cancel)
          if let form = answer.form {
            guard model.mode == .extensionList else { return }
            let list = (model.query, model.selected?.id)
            return show(form, of: command, from: list)
          }
          // What it asks once it has looked, as Git Repos' Remove Repo checks for unsaved work first.
          if let confirm = answer.confirm {
            // Closed or left meanwhile: no card whose Return trashes should turn up later.
            guard panel.isVisible, model.mode == .extensionList else { return }
            model.menu = nil
            model.confirmation = Confirmation(
              icon: .file(command.icon), title: confirm.title, message: confirm.message ?? "",
              confirmTitle: confirm.action.title,
              action: .extensionRun(key, confirm.action, confirmed: true),
              isDestructive: confirm.action.style == "destructive")
            return
          }
          // Its choices where the row's actions were, as a built-in's submenu opens.
          if let menu = answer.menu {
            guard model.mode == .extensionList else { return }
            let items = Search.menu(for: menu.actions, command: command, nested: true)
            guard !items.isEmpty else { return NSSound.beep() }
            model.menu = OpenMenu(title: menu.title ?? action.title, items: items, isRoot: false)
            return
          }
          // Without one, what's shown stays until the command is over. A live command's for
          // what was typed then is asked for again when more was typed since.
          if let list = answer.list {
            if command.shows(answerFor: query, typed: model.query) {
              openExtension = (command, list, query)
            } else if model.mode == .extensionList {
              askList(command)
            }
          }
          // Text it answers closes the panel, as a row's own copy does.
          if model.mode == .extensionList, let text = answer.copy { perform(.copy(text)) }
          if model.mode == .extensionList { refreshRows(selecting: model.selected?.id) }
        }
      }
      DispatchQueue.main.async { [weak self] in
        guard let self else { return }
        if waitingAction === cancel { waitingAction = nil }
        guard !extensionEnded(cancel, command, result) else { return }
        switch result {
        // It left nothing for the list's place: the command is asked for its list again.
        case .success(let answer) where answer.asksForList:
          if panel.isVisible, model.mode == .extensionList, openExtension?.command == command {
            askList(command, afterAction: true, saysFailure: answer.hud == nil)
          } else {
            // Left meanwhile: the list as kept may hold what the action removed.
            lastLists[key] = nil
          }
        // Stopped by leaving or by the next run, which says nothing.
        case .success, .failure(.cancelled): break
        case .failure(let failure):
          HUD.show("\(command.manifest.title): \(failure.message)", .failed)
        }
      }
    }
  }

  /// An extension's `form` command: it runs for its form, which opens as a `list` command's
  /// list does.
  private func openExtensionForm(_ command: ExtensionCommand) {
    // As it was when asked, as for a list.
    let (wasVisible, mode) = (panel.isVisible, model.mode)
    let preferences = extensionPreferences[command.manifest.name] ?? [:]
    // A draft kept from last time is handed back, for the command to fill its form from.
    let draft = draftStore.drafts.forms?[command.settingsKey]?.values
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let result = ExtensionRunner.form(
        command, draft: draft ?? [:], preferences: preferences, path: ScriptRunner.loginPath)
      DispatchQueue.main.async { [weak self] in
        guard let self, panel.isVisible == wasVisible, model.mode == mode else { return }
        switch result {
        case .success(let form):
          show(form, of: command, from: nil)
          if draft != nil { formOpening = nil }
        case .failure(let failure):
          HUD.show("\(command.manifest.title): \(failure.message)", .failed)
        }
      }
    }
  }

  /// Shows a form `command` answered, its fields as it filled them: over the list a row's
  /// action opened it `from`, or as the command's own view.
  private func show(
    _ form: ExtensionForm, of command: ExtensionCommand, from list: (query: String, row: String?)?
  ) {
    // Its own hotkey closes its form, as open(_:) has it; another form command's takes its place.
    let isSameCommand = openForm?.command.settingsKey == command.settingsKey
    openForm = (command, list)
    formOpening = form.values
    model.extensionForm = form
    model.extensionFormValues = form.values
    model.extensionFormErrors = [:]
    // A form taking another's place isn't drawn anew, so its first field is asked for the keys.
    model.extensionFormFocusRequest =
      panel.isVisible && model.mode == .extensionForm && !isSameCommand
      ? form.fields.first { ["text", "textarea"].contains($0.type) }?.name : nil
    // The list's too, which a submit may answer.
    model.extensionTitle = command.manifest.title
    model.extensionCommand = (command.command.title, command.icon)
    guard list != nil else { return open(.extensionForm, toggles: isSameCommand) }
    model.mode = .extensionForm
    // Hidden meanwhile, the form is what the hotkey brings back, not the list it was left on.
    leftOpen?.mode = .extensionForm
    update("")
  }

  /// ⌘↵ in an extension's form: its command runs again with what the fields hold, off the main
  /// thread. Errors it answers show under their fields; a list takes the form's place; with
  /// neither, a form over a list goes back to it, asked for again, and a command's own closes
  /// the panel, as a `run` command does. A failure leaves the form as it was typed.
  private func submitExtensionForm() {
    guard let form = model.extensionForm, let (command, list) = openForm else {
      return NSSound.beep()
    }
    // One at a time: a second ⌘Return before the answer would submit it twice.
    guard !isRunningExtensionAction else { return NSSound.beep() }
    isSubmittingExtensionForm = true
    let values = model.extensionFormValues
    let preferences = extensionPreferences[command.manifest.name] ?? [:]
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let result = ExtensionRunner.submit(
        command, values: values, data: form.data, preferences: preferences,
        path: ScriptRunner.loginPath)
      // Back at its list, the command is asked for it again, as after a run action.
      let fresh: Result<ExtensionList, ExtensionRunner.Failure>? =
        if case .success(.done) = result, let list {
          ExtensionRunner.list(
            command, query: command.query(for: list.query), preferences: preferences,
            path: ScriptRunner.loginPath)
        } else {
          nil
        }
      DispatchQueue.main.async { [weak self] in
        self?.isSubmittingExtensionForm = false
        let title = command.manifest.title
        let answer: ExtensionRunner.SubmitAnswer
        switch result {
        case .success(let got): answer = got
        case .failure(let failure): return HUD.show("\(title): \(failure.message)", .failed)
        }
        switch answer {
        case .errors(let errors):
          // One for no field that's drawn has nowhere under the form to show.
          if !errors.keys.contains(where: { form.values[$0] != nil }),
            let first = errors.min(by: { $0.key < $1.key })
          {
            HUD.show("\(title): \(first.value)", .failed)
          }
        case .form(_, let hud): if let hud { HUD.show(hud) }
        case .list(_, let hud), .done(let hud): if let hud { HUD.show(hud, .on) }
        }
        guard let self else { return }
        // Sent: its draft goes even with the panel hidden meanwhile, or it would be sent twice.
        switch answer {
        case .list, .done:
          if list == nil {
            dropFormDraft(command.settingsKey)
            // Left meanwhile and kept to come back to: it's sent, so it doesn't come back.
            if model.mode != .extensionForm, model.extensionForm == form {
              model.extensionForm = nil
              model.extensionFormValues = [:]
            }
          }
        case .errors, .form: break
        }
        // A form left meanwhile, or another's in its place, isn't this answer's to change.
        guard model.mode == .extensionForm, model.extensionForm == form,
          openForm?.command == command
        else { return }
        switch answer {
        case .form(let fresh, _):
          // The command's own, made from what was sent: its fields and data replace the old.
          model.extensionForm = fresh
          model.extensionFormValues = fresh.values
          model.extensionFormErrors = [:]
          // What's typed is a draft whatever the new form holds.
          if list == nil { formOpening = nil }
          return
        case .errors(let errors):
          model.extensionFormErrors = errors
          model.extensionFormFocusRequest =
            form.fields.filter { ["text", "textarea"].contains($0.type) }.compactMap(\.name)
            .first { errors[$0] != nil }
          return
        case .list(let shown, _):
          // The submit's own list is what answers the query it's shown under.
          openExtension = (command, shown, command.query(for: list?.query ?? ""))
          model.mode = .extensionList
          update(list?.query ?? "")
        case .done(let hud):
          if let list {
            switch fresh {
            case .success(let shown)?:
              openExtension = (command, shown, command.query(for: list.query))
            // Not over the submit's own line: the list stays as it was either way.
            case .failure(let failure)? where hud == nil:
              HUD.show("\(title): \(failure.message)", .failed)
            default: break
            }
            model.mode = .extensionList
            update(list.query)
            refreshRows(selecting: list.row)
          } else {
            // Gone before the panel is, which would keep what's typed as a draft again.
            model.extensionForm = nil
            hide()
          }
        }
        // Submitted: left filled in, a hotkey bringing the form back could submit it again.
        model.extensionForm = nil
        model.extensionFormValues = [:]
        // Hidden meanwhile, the list is what the hotkey brings back, not the form.
        leftOpen?.mode = model.mode
      }
    }
  }

  /// Runs a Script Command as its mode says: silent closes the panel and shows the last line
  /// over the screen; compact keeps the panel and shows it over the footer; fullOutput opens a
  /// view that shows all of it once the script ends. A failure shows the exit code and the last
  /// line of what the script printed.
  private func runScript(_ path: String) {
    guard let script = scripts.first(where: { $0.url.path == path }) else {
      return onError("That script is gone from its folder.")
    }
    // Read before a silent one hides the panel, which drops them.
    let values = model.argumentValues[path] ?? []
    if let missing = script.firstMissing(in: values) { return askForArgument(missing, of: script) }
    if script.needsConfirmation, confirmedScript != path { return askToRun(script) }
    confirmedScript = nil
    // Typed for this run, as Raycast's fields empty once it runs; a password isn't kept, and a
    // dropdown's choice is.
    forgetTyped(path)
    // Opened only to ask, from a hotkey: it goes with the question, as System Actions' does,
    // unless the output is to show in it.
    if openedForQuestion {
      openedForQuestion = false
      if script.mode == .compact, panel.isVisible { hide() }
    }
    // Hidden already when its hotkey ran it: what was left open there stays.
    if script.mode == .silent, panel.isVisible { hide() }
    if script.mode == .fullOutput {
      outputRun += 1
      model.scriptOutput = (script.title, nil, false)
      // Already showing another's output: open() would take it as a toggle and close.
      if !(panel.isVisible && model.mode == .scriptOutput) { open(.scriptOutput) }
    }
    let run = outputRun
    ScriptRunner.run(script, arguments: script.processArguments(values)) { [weak self] result in
      DispatchQueue.main.async {
        MainActor.assumeIsolated { self?.finish(script, result, run: run) }
      }
    }
  }

  private func finish(_ script: ScriptCommand, _ result: ScriptRunner.Result, run: Int) {
    let failed = result.status != 0
    if script.mode == .fullOutput {
      // Shown only while its view is still the one open for this run.
      guard model.mode == .scriptOutput, run == outputRun else { return }
      // stdout, then stderr (not interleaved): many tools log to stderr even when they succeed.
      let parts = [result.output, result.errors, failed ? "Exit code \(result.status)" : ""]
        .map { $0.trimmingCharacters(in: .newlines) }.filter { !$0.isEmpty }
      let shown = ScriptCommand.plain(parts.joined(separator: "\n"))
      model.scriptOutput = (script.title, shown.isEmpty ? "No output" : shown, failed)
      return
    }
    let line =
      failed
      ? "“\(script.title)” failed (exit \(result.status)): "
        + (ScriptCommand.lastLine(of: result.errors) ?? ScriptCommand.lastLine(of: result.output)
          ?? "no output")
      : ScriptCommand.lastLine(of: result.output)
    guard let line else { return }
    // Compact shows it in the panel while it's still open there; otherwise over the screen.
    guard script.mode == .compact, panel.isVisible else {
      return HUD.show(line, failed ? .failed : .none)
    }
    showToast(line, failed: failed)
  }

  /// A line in the footer for a moment, as a compact script's output or Raycast's "Pinned".
  private func showToast(_ text: String, failed: Bool = false) {
    // Counted as it shows, so only a newer toast keeps this one's timer from clearing it.
    scriptRun += 1
    let run = scriptRun
    model.toast = (text, failed)
    DispatchQueue.main.asyncAfter(deadline: .now() + (failed ? 4 : 2.5)) { [weak self] in
      MainActor.assumeIsolated {
        if self?.scriptRun == run { self?.model.toast = nil }
      }
    }
  }

  /// Whether anything is typed in Create Snippet's form.
  private var snippetStarted: Bool {
    !(model.draft.name + model.draft.text + (model.draft.keyword ?? "") + model.tagsText).isEmpty
      || model.draft.icon != nil
  }

  private func dropFormDraft(_ key: String) {
    saveDrafts { drafts in
      drafts.forms?[key] = nil
      if drafts.forms?.isEmpty == true { drafts.forms = nil }
    }
  }

  /// Keeps what's typed in a new snippet as a draft as its form is left, or drops
  /// the draft once the form is emptied, as Raycast's Drafts do.
  private func stashDraft() {
    // A borrowed form's fields (Save as, Duplicate Quicklink) aren't a draft: the form's own come
    // back instead.
    if model.returnsTo != nil || model.setAside != nil { return putBackSetAside() }
    switch model.mode {
    case .snippetForm where model.formSource == nil:
      let started = snippetStarted
      let snippet = model.draft
      let tags = model.tagsText
      saveDrafts { drafts in
        drafts.snippet = started ? snippet : nil
        drafts.snippetTags = started ? tags : nil
      }
    case .extensionForm:
      // A form command's own, not a row's: that one is an edit of what's there.
      guard let form = model.extensionForm, let (command, list) = openForm, list == nil else {
        return
      }
      let values = model.extensionFormValues
      // Emptied, it's no draft, as the built-in forms' aren't.
      let started = values != formOpening && !form.draftName(of: values).isEmpty
      saveDrafts { drafts in
        var forms = drafts.forms ?? [:]
        forms[command.settingsKey] =
          started
          ? SavedDrafts.FormDraft(values: values, name: form.draftName(of: values)) : nil
        drafts.forms = forms.isEmpty ? nil : forms
      }
    default: break
    }
  }

  /// Ends a Save as form: Create Snippet's and Create Quicklink's drafts as they were before it.
  private func putBackSetAside() {
    model.returnsTo = nil
    guard let setAside = model.setAside else { return }
    model.draft = setAside.snippet
    model.tagsText = setAside.tags
    model.quicklinkDraft = setAside.quicklink
    model.setAside = nil
  }

  /// Sets Create Snippet's and Create Quicklink's drafts aside for a Save as form.
  private func setDraftsAside() {
    if model.setAside == nil {
      model.setAside = (model.draft, model.tagsText, model.quicklinkDraft)
    }
  }

  /// Changes the saved drafts, saying why when they can't be written.
  private func saveDrafts(_ change: (inout SavedDrafts) -> Void) {
    var drafts = draftStore.drafts
    change(&drafts)
    do { try draftStore.save(drafts) } catch { onError(error.localizedDescription) }
  }

  /// A question takes every key while it's up, answering Return and Esc itself: nothing reaches
  /// the field behind it, a form's text or an argument about to run, nor an input method
  /// still composing there.
  private func answerQuestion(_ event: NSEvent) -> Bool {
    let modified = !event.modifierFlags.intersection([.option, .control, .command]).isEmpty
    switch Int(event.keyCode) {
    // ⌥↵ and the like are dropped too: in a field they'd add a line to it.
    case kVK_Return, kVK_ANSI_KeypadEnter:
      guard !modified else { break }
      NSTextInputContext.current?.discardMarkedText()
      handle(.submit)
    case kVK_Escape:
      NSTextInputContext.current?.discardMarkedText()
      handle(.cancel)
    default: break
    }
    return true
  }

  /// Whether Return on `row` only opens a list of its own in the panel, to be left again with Esc:
  /// a command a mode belongs to, or an extension's `list` command. Anything that
  /// acts at once (an app, a system action, a `run` command) isn't, so Tab never sets one off.
  private func opensItsList(_ row: SearchResult) -> Bool {
    switch row.action {
    case .run(let command): LauncherMode.allCases.contains { !$0.isForm && $0.command == command }
    case .openExtension(let key):
      ["list", "calendar"].contains(extensions.first { $0.settingsKey == key }?.command.mode)
    default: false
    }
  }

  /// The selected command's argument fields, when it takes any.
  private var argumentFields: [ScriptCommand.Argument] {
    model.argumentScript.flatMap { model.scriptArguments[$0] } ?? []
  }

  /// Tab or ⇧Tab from `field` (nil: the search field), as Raycast's: through every field,
  /// dropdowns too, and past either end back to the search field.
  private func focusArgument(from field: Int?, back: Bool) {
    guard !argumentFields.isEmpty else { return }
    focusArgument(
      ArgumentFieldNavigation.next(from: field, count: argumentFields.count, back: back))
  }

  /// Gives the keys to the argument field at `index`, or back to the search field for nil,
  /// which then selects what it holds.
  private func focusArgument(_ index: Int?) {
    model.argumentMenu = nil
    guard let index, argumentFields.indices.contains(index) else {
      model.argumentDropdown = nil
      guard model.isEditingArgument else { return }
      model.isEditingArgument = false
      model.searchSelectsAll = true
      model.searchFieldID += 1
      return
    }
    model.isEditingArgument = true
    if argumentFields[index].type == .dropdown {
      // No control holds the focus, so no field takes the keys the panel hands the dropdown.
      model.argumentDropdown = index
      panel.makeFirstResponder(nil)
    } else {
      model.argumentDropdown = nil
      model.argumentFocusRequest = index
    }
  }

  /// Drops what's typed in the fields of `key` (a script's path, or a command's settings key),
  /// keeping its dropdowns' choices for next time, as Raycast does.
  private func forgetTyped(_ key: String) {
    model.argumentValues[key] = model.argumentValues[key].flatMap {
      ArgumentFieldNavigation.keepingChoices($0, of: model.scriptArguments[key] ?? [])
    }
  }

  /// What's chosen in the argument dropdown at `index`: "" until a choice is made.
  private func chosen(at index: Int) -> String {
    guard let path = model.argumentScript, let values = model.argumentValues[path],
      values.indices.contains(index)
    else { return "" }
    return values[index]
  }

  private func choose(_ value: String, at index: Int) {
    guard let path = model.argumentScript else { return }
    var values = model.argumentValues[path] ?? []
    if values.count < argumentFields.count {
      values += Array(repeating: "", count: argumentFields.count - values.count)
    }
    values[index] = value
    model.argumentValues[path] = values
  }

  /// Opens the focused dropdown's list, its highlight on the choice made, if it's listed.
  private func openArgumentMenu(filter: String) {
    guard let index = model.argumentDropdown else { return }
    model.argumentMenu = (filter: filter, highlight: 0)
    let current = chosen(at: index)
    // Read first: reading the choices while writing the menu in one statement traps.
    let highlight = model.argumentChoices.firstIndex { $0.value == current } ?? 0
    model.argumentMenu?.highlight = highlight
  }

  private func chooseArgument(_ choice: Int) {
    let choices = model.argumentChoices
    guard let index = model.argumentDropdown, choices.indices.contains(choice) else { return }
    choose(choices[choice].value, at: index)
    model.argumentMenu = nil
  }

  /// Keys for the focused argument dropdown, and its open list, as Raycast's take them.
  private func typeIntoArgumentDropdown(_ event: NSEvent) -> Bool {
    guard let index = model.argumentDropdown, argumentFields.indices.contains(index) else {
      return false
    }
    // Over the dropdown, an open ⌘K menu or Set Alias… card takes the arrows and Return, which
    // no field is there to pass on.
    if model.menu != nil || model.configureEditor != nil {
      switch Int(event.keyCode) {
      case kVK_UpArrow: handle(.up)
      case kVK_DownArrow: handle(.down)
      case kVK_Return, kVK_ANSI_KeypadEnter: handle(.submit)
      default: return false
      }
      return true
    }
    // ⌘ and ⌃ keys stay shortcuts, as ⌘K for the actions.
    guard event.modifierFlags.isDisjoint(with: [.command, .control]) else { return false }
    let key = Int(event.keyCode)
    let back = event.modifierFlags.contains(.shift)
    let text = event.characters ?? ""
    let printable =
      !text.isEmpty
      && text.unicodeScalars.allSatisfy {
        !CharacterSet.controlCharacters.contains($0) && !(0xF700...0xF8FF).contains($0.value)
      }
    // Esc is the panel's: it clears what's typed in the list, then closes it.
    if key == kVK_Escape { return false }
    if let menu = model.argumentMenu {
      let count = model.argumentChoices.count
      switch key {
      case kVK_UpArrow:
        model.argumentMenu?.highlight = max(menu.highlight - 1, 0)
      case kVK_DownArrow:
        model.argumentMenu?.highlight = min(menu.highlight + 1, max(count - 1, 0))
      case kVK_Return, kVK_ANSI_KeypadEnter:
        chooseArgument(menu.highlight)
      case kVK_Tab:
        focusArgument(from: index, back: back)
      case kVK_Delete, kVK_ForwardDelete:
        model.argumentMenu = (filter: String(menu.filter.dropLast()), highlight: 0)
      default:
        guard printable else { return true }
        model.argumentMenu = (filter: menu.filter + text, highlight: 0)
      }
      return true
    }
    let values = (argumentFields[index].data ?? []).map(\.value)
    switch key {
    case kVK_UpArrow, kVK_DownArrow:
      choose(
        ArgumentFieldNavigation.step(chosen(at: index), in: values, up: key == kVK_UpArrow),
        at: index)
    case kVK_Space:
      openArgumentMenu(filter: "")
    case kVK_Tab:
      focusArgument(from: index, back: back)
    case kVK_Return, kVK_ANSI_KeypadEnter:
      handle(.submit)
    default:
      // A letter opens the list, filtered by it.
      guard printable else { return false }
      openArgumentMenu(filter: text)
    }
    return true
  }

  /// A space typed right after the alias of a command that takes arguments goes into its first
  /// field instead, as Raycast's: the alias then a space, and its first argument is next.
  private func spaceAfterAlias(_ event: NSEvent) -> Bool {
    guard event.keyCode == UInt16(kVK_Space),
      event.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift]),
      model.mode == .root, model.menu == nil, model.configureEditor == nil,
      !model.isEditingArgument, model.argumentDropdown == nil,
      (panel.firstResponder as? NSTextView)?.hasMarkedText() != true,
      ArgumentFieldNavigation.spaceEntersFields(
        previous: model.query, query: model.query + " ", alias: model.selected?.keyword,
        takesArguments: !argumentFields.isEmpty)
    else { return false }
    focusArgument(0)
    return true
  }

  /// Space in the calendar marks the cursor's day instead of typing; after an open ⌘K menu, which
  /// takes it as typing, and Japanese input, which converts with it.
  private func spaceMarksDay(_ event: NSEvent) -> Bool {
    guard event.keyCode == UInt16(kVK_Space),
      event.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift]),
      model.mode.isCalendar, model.menu == nil, model.configureEditor == nil,
      (panel.firstResponder as? NSTextView)?.hasMarkedText() != true
    else { return false }
    model.dates.mark()
    refreshRows()
    askCalendar()
    return true
  }

  /// As dupin's: Space on the empty root search switches to Search Files, and after `in` to Search
  /// in Files; ⌫ on their empty field goes back. Not while Japanese input converts with them.
  private func switchFileSearch(_ event: NSEvent) -> Bool {
    guard model.menu == nil, model.configureEditor == nil, !model.isEditingArgument,
      model.argumentDropdown == nil,
      (panel.firstResponder as? NSTextView)?.hasMarkedText() != true
    else { return false }
    switch Int(event.keyCode) {
    case kVK_Space, kVK_Tab:
      guard event.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift]),
        model.mode == .root, items[BuiltinCommand.searchFiles.settingsKey]?.isEnabled ?? true
      else { return false }
      // Space alone opens Search Files; after `in`, Space or Tab opens Search in Files, as dupin's.
      if model.query.isEmpty, event.keyCode == kVK_Space {
        open(.files)
      } else if model.query == "in",
        !model.results.contains(where: { $0.keyword?.lowercased() == "in" })
      {
        // An alias or Quicklink keyword "in" of the user's own keeps its space.
        open(.filesContent)
      } else {
        return false
      }
    // Not held: clearing a long query mustn't run on into the root search.
    case kVK_Delete where !event.isARepeat:
      guard model.mode == .files || model.mode == .filesContent, model.query.isEmpty else {
        return false
      }
      handle(.back)
    default: return false
    }
    return true
  }

  /// Letters typed while a list's filter is open go to its search line, and Delete takes the last
  /// one back.
  private func typeIntoFilter(_ event: NSEvent) -> Bool {
    guard let list = model.formMenu, list.id == FormMenu.filterID else { return false }
    if event.keyCode == UInt16(kVK_Delete) || event.keyCode == UInt16(kVK_ForwardDelete) {
      model.formMenu?.filter = String(list.filter.dropLast())
      model.formMenu?.highlight = 0
      return true
    }
    // ⌘ and ⌃ keys stay shortcuts, as ⌘P closes it.
    guard event.modifierFlags.isDisjoint(with: [.command, .control]) else { return false }
    // Printable text only: arrows and the like come as function-key characters.
    guard let text = event.characters, !text.isEmpty,
      text.unicodeScalars.allSatisfy({
        !CharacterSet.controlCharacters.contains($0) && !(0xF700...0xF8FF).contains($0.value)
      })
    else { return false }
    model.formMenu?.filter = list.filter + text
    model.formMenu?.highlight = 0
    return true
  }

  /// Letters typed while a menu is open go to its "Search for actions…", and Delete takes the
  /// last one back; arrows, Return and Esc still reach the field, and shortcuts still fire.
  private func typeIntoMenu(_ event: NSEvent) -> Bool {
    guard model.menu != nil, model.configureEditor == nil else {
      return false
    }
    // Read first: reading the menu while writing it in one statement traps.
    let filter = model.menu?.filter ?? ""
    if event.keyCode == UInt16(kVK_Delete) || event.keyCode == UInt16(kVK_ForwardDelete) {
      // Nothing typed: the key does nothing, and the selection stays.
      guard !filter.isEmpty else { return true }
      let flags = event.modifierFlags
      // ⌘⌫ clears it, ⌥⌫ takes the last word, ⌫ the last letter, as a field does.
      let kept =
        flags.contains(.command)
        ? ""
        : flags.contains(.option)
          ? String(
            filter.trimmingCharacters(in: .whitespaces).reversed()
              .drop { !$0.isWhitespace }.reversed())
          : String(filter.dropLast())
      model.menu?.filter = kept
      model.menu?.selection = 0
      return true
    }
    // ⌘V pastes into the filter, one line of it.
    if event.modifierFlags.intersection([.command, .control, .option]) == .command,
      event.charactersIgnoringModifiers?.lowercased() == "v"
    {
      let pasted = NSPasteboard.general.string(forType: .string) ?? ""
      model.menu?.filter =
        filter + (pasted.split(whereSeparator: \.isNewline).first.map(String.init) ?? "")
      model.menu?.selection = 0
      return true
    }
    // Other ⌘ and ⌃ keys are shortcuts, for the menu's actions.
    guard event.modifierFlags.isDisjoint(with: [.command, .control]) else { return false }
    // Printable text only: arrows and the like come as function-key characters.
    guard let text = event.characters, !text.isEmpty,
      text.unicodeScalars.allSatisfy({
        !CharacterSet.controlCharacters.contains($0) && !(0xF700...0xF8FF).contains($0.value)
      })
    else { return false }
    model.menu?.filter += text
    model.menu?.selection = 0
    return true
  }

  /// A row opened from the root search, by Return (⌥↵ and ⇧↵ too), a click, or its ⌘K action or
  /// shortcut that runs it (`running`; nil for the row's own), with what was typed, as Raycast
  /// ranks it. Not Show in Finder, the copies, Configure, favorites, Reset Ranking, Disable or
  /// the app's Quit: those don't open the item.
  private func rank(_ row: SearchResult, running action: SearchResult.Action? = nil) {
    guard model.mode == .root, let key = row.rankingKey else { return }
    let action = action ?? row.action
    guard action == row.action else { return }
    // A typed Quicklink's or a fallback's query is what it searches for, not a name it was
    // picked for: counted without it.
    let query = row.itemKey == key ? model.query : ""
    editRanking { $0.record(key, query: query) }
  }

  /// The selected row's ⌘K action, when it opens the row; not the root ⌘K's.
  private func rank(fromMenu action: SearchResult.Action) {
    guard model.menu?.isRoot == false, let selected = model.selected else { return }
    rank(selected, running: action)
  }

  /// An item's hotkey opened it: a use, with no query.
  func recordUse(of key: String) {
    editRanking { $0.record(key) }
  }

  private func editRanking(_ change: (inout Ranking) -> Void) {
    var ranking = rankingStore.ranking
    change(&ranking)
    do { try rankingStore.save(ranking) } catch { onError(error.localizedDescription) }
  }

  /// Selects the row of the item with `key` after a favorite moved it, by its key rather than
  /// its row ID.
  private func select(itemKey key: String) {
    if let index = model.results.firstIndex(where: { $0.itemKey == key }) {
      model.selection = index
    }
  }

  /// The calendar's change for an arrow, with ⇧ stretching the range, a click on a day or the
  /// header's arrows; nil for the rest.
  private func dateMove(_ command: SearchCommand) -> ((inout DateSelection) -> Void)? {
    let shift = NSApp.currentEvent?.modifierFlags.contains(.shift) ?? false
    let step: (Int) -> (inout DateSelection) -> Void = { days in
      shift ? { $0.extend(by: days) } : { $0.move(by: days) }
    }
    switch command {
    case .left: return step(-1)
    case .right: return step(1)
    case .up: return step(-7)
    case .down: return step(7)
    case .pickDay(let day, let command, let shift):
      return { $0.click(day, command: command, shift: shift) }
    case .showMonth(let months): return { $0.showMonth(by: months) }
    default: return nil
    }
  }

  /// Where an arrow moves the emoji grid's selection: ←→ by one, ↑↓ to the same column of the
  /// row above or below, across sections; nil for other commands.
  private func gridSelection(after command: SearchCommand) -> Int? {
    let columns = model.emojiColumns
    // Each item's section, row and column, in display order.
    let cells = model.sections.enumerated().flatMap { section, entry in
      entry.results.indices.map { (section: section, row: $0 / columns, column: $0 % columns) }
    }
    guard cells.indices.contains(model.selection) else { return nil }
    let here = cells[model.selection]
    let rows = cells.indices.map { (cells[$0].section, cells[$0].row) }
    // Row keys in display order, each with its first index.
    let starts = cells.indices.filter { $0 == 0 || rows[$0] != rows[$0 - 1] }
    guard let rowIndex = starts.lastIndex(where: { $0 <= model.selection }) else { return nil }
    func cell(inRow row: Int) -> Int {
      let start = starts[row]
      let end = row + 1 < starts.count ? starts[row + 1] : cells.count
      return min(start + here.column, end - 1)
    }
    switch command {
    case .left: return max(model.selection - 1, 0)
    case .right: return min(model.selection + 1, cells.count - 1)
    case .up: return rowIndex == 0 ? model.selection : cell(inRow: rowIndex - 1)
    case .down: return rowIndex + 1 < starts.count ? cell(inRow: rowIndex + 1) : model.selection
    default: return nil
    }
  }

  private func toggleMenu(root: Bool) {
    let wantsRoot = root || model.selected == nil
    guard model.menu?.isRoot != wantsRoot else {
      model.menu = nil
      return
    }
    if !wantsRoot, let selected = model.selected {
      model.menu = OpenMenu(
        title: selected.title, items: selected.actions, isRoot: false,
        pasteTarget: model.pasteTarget)
    } else {
      let version =
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
      model.menu = OpenMenu(
        title: ["Ripcord", version.map { "v\($0)" }].compactMap { $0 }.joined(separator: " "),
        items: BuiltinCommand.rootMenu, isRoot: true)
    }
  }

  private func handleKeyEquivalent(_ event: NSEvent) -> Bool {
    let flags = event.modifierFlags.intersection([.control, .option, .shift, .command])
    // ⌃ too, for Raycast's ⌃X Delete.
    // Shortcuts would act behind a question; only its Return and Esc count.
    guard model.confirmation == nil, !flags.isDisjoint(with: [.command, .control]),
      // Without Shift, so ⇧⌘, reads as "," (charactersIgnoringModifiers keeps Shift and gives
      // "<"). With ⌘ when it's held, so Kana and Dvorak-QWERTY ⌘ give its Latin letters; without
      // it for ⌃X and the like, which read as the layout types them.
      let key = event.characters(
        byApplyingModifiers: flags.contains(.command) ? .command : [])?.lowercased()
    else { return false }
    // An accessory app has no Edit menu, so ⌘X/C/V/A never reach the search field otherwise.
    let editing = [
      "x": #selector(NSText.cut(_:)), "c": #selector(NSText.copy(_:)),
      "v": #selector(NSText.paste(_:)), "a": #selector(NSText.selectAll(_:)),
    ]
    // ⌘C copies text selected in the search field; with none selected, a row's ⌘C has it.
    let rowTakesCopy =
      key == "c" && !model.mode.isForm
      && ((panel.firstResponder as? NSTextView)?.selectedRange().length ?? 0) == 0
      && model.selected?.actions.contains { $0.shortcut == "⌘C" } == true
    if flags == .command, let selector = editing[key], !rowTakesCopy {
      return NSApp.sendAction(selector, to: nil, from: panel)
    }
    // Undo and redo, for the same reason; they matter in Create Snippet's editor.
    if key == "z", flags == .command || flags == [.command, .shift] {
      return NSApp.sendAction(
        flags.contains(.shift) ? Selector(("redo:")) : Selector(("undo:")), to: nil, from: panel)
    }
    // Set Alias… keeps the keys to its field; the row's shortcuts would act behind it.
    if model.configureEditor != nil { return false }
    if flags == .command, key == "\r", model.mode.isForm {
      saveForm()
      return true
    }
    // An extension's calendar with no answer to show: ⌘↵ waits for its second action, and ⌘K
    // has none to list yet, where Ripcord's own menu would open.
    if model.mode == .extensionCalendar, model.selected == nil, flags == .command,
      key == "\r" || key == "k"
    {
      if key == "k" || calendarActs(1) { NSSound.beep() }
      return true
    }
    if flags == .command, key == "k", !model.mode.isForm {
      toggleMenu(root: false)
      return true
    }
    // ⌘P opens the list's filter at the search bar's end, as Raycast's dropdowns, and closes it.
    if flags == .command, key == "p", model.filterMenus > 0, model.menu == nil {
      model.filterMenuToggle += 1
      return true
    }
    let symbols: [(NSEvent.ModifierFlags, String)] = [
      (.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘"),
    ]
    // Arrows by their key, as the menu writes them, for Move Favorite Up and Down: the layout
    // translates them to control characters, not the arrow function keys.
    let arrows = [kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_LeftArrow: "←", kVK_RightArrow: "→"]
    let shortcut =
      symbols.filter { flags.contains($0.0) }.map(\.1).joined()
      + (arrows[Int(event.keyCode)] ?? (key == "\r" ? "↵" : key.uppercased()))
    // ⌘N creates a snippet even when Search Snippets lists none.
    let create = MenuAction(
      title: "Create Snippet", symbol: "plus", shortcut: "⌘N", action: .run(.createSnippet))
    // ⌘N creates a note even when Search Notes lists none.
    let createNote = MenuAction(
      title: "Create Note", symbol: "plus", shortcut: "⌘N", action: .run(.createNote))
    let candidates =
      (model.selected?.actions ?? []) + BuiltinCommand.rootMenu
      + (model.mode == .snippets ? [create] : []) + (model.mode == .notes ? [createNote] : [])
    guard let match = candidates.first(where: { $0.shortcut == shortcut }) else { return false }
    if let selected = model.selected { rank(selected, running: match.action) }
    perform(match.action)
    return true
  }

  /// A running app's Hide, Quit, Force Quit or Restart, with Raycast's messages. Looked up now:
  /// the row was made when the panel opened, and the app may have quit since.
  private func control(_ key: String, _ control: SearchResult.AppControl) {
    guard
      let app = NSWorkspace.shared.runningApplications.first(where: {
        $0 != .current && ($0.bundleIdentifier ?? $0.bundleURL?.path) == key
      })
    else { return NSSound.beep() }
    let name = app.localizedName ?? "the app"
    switch control {
    case .hide:
      if !app.hide() { NSSound.beep() }
    case .quit:
      app.terminate() ? HUD.show("Quit \(name)", .done) : NSSound.beep()
    case .forceQuit:
      app.forceTerminate() ? HUD.show("Force quit \(name)", .done) : NSSound.beep()
    case .restart:
      if let message = SystemActions.relaunch(app) {
        HUD.show(message, .failed)
      } else {
        HUD.show("Restarted \(name)", .done)
      }
    }
  }

  /// Runs a result's action; also what app, command and Quicklink hotkeys call.
  func perform(_ action: SearchResult.Action) {
    // An action of an extension's calendar's answer, however it was asked for: only the answer
    // for the days picked now acts.
    if model.mode == .extensionCalendar,
      let index = model.selected?.actions.firstIndex(where: { $0.action == action }),
      !calendarActs(index)
    {
      model.menu = nil
      return
    }
    // Like Raycast, the panel stays open and glides home, so the reset is visible at once.
    if action == .run(.resetWindowPosition) { return resetPosition() }
    if case .pick(let index) = action {
      guard pickItems.indices.contains(index) else { return NSSound.beep() }
      finishPick(pickItems[index])
      return hide()
    }
    if action == .run(.clipboardHistory) {
      // Entries past their retention go as the list opens, though nothing new was copied.
      clipboard.prune()
      return open(.clipboard)
    }
    if action == .run(.searchSnippets) { return open(.snippets) }
    if action == .run(.store) { return openStore() }
    if case .store(let storeAction) = action { return store(storeAction) }
    if action == .run(.runningApplications) { return open(.runningApps) }
    if action == .run(.searchFiles) { return open(.files) }
    // "f report" at the root: Search Files, looking for what was typed after its alias.
    if case .searchFiles(let text) = action {
      open(.files)
      return update(text)
    }
    if case .searchSnippets(let text) = action {
      open(.snippets)
      return update(text)
    }
    if action == .run(.searchQuicklinks) { return open(.quicklinks) }
    if action == .run(.searchScriptCommands) { return open(.scriptCommands) }
    if case .extensionAlternate(let key) = action {
      guard let command = extensions.first(where: { $0.settingsKey == key }),
        command.command.mode == "run", command.command.alternate != nil
      else { return NSSound.beep() }
      return runExtension(command, alternate: true)
    }
    if case .openExtension(let key) = action {
      // Switched off in Settings, with its extension: a hotkey or favorite left on it does nothing.
      guard let command = extensions.first(where: { $0.settingsKey == key }),
        items[ExtensionCommand.settingsKey(of: command.manifest)]?.isEnabled != false
      else { return NSSound.beep() }
      if command.command.mode == "run" { return runExtension(command) }
      if command.command.mode == "form" { return openExtensionForm(command) }
      if command.command.mode == "calendar" { return openCalendar(command) }
      if command.command.mode == "background" { return startBackground(command) }
      // Over an extension's open list, its own hotkey's too, the panel closes, as open(_:) has
      // it: nothing is asked for a list that won't show, which could start what only leaving
      // its screen stops.
      if panel.isVisible, model.mode == .extensionList { return hide() }
      let preferences = extensionPreferences[command.manifest.name] ?? [:]
      // Another list's command still running is stopped first, as this one's own is.
      model.extensionRunning = nil
      // Its screen shows at once, while a fresh list is asked for: with the list as it last
      // answered, or without rows the first time since Ripcord started (#404).
      let known = lastLists[key]
      let cancel = ExtensionRunner.Cancel()
      // Nothing to come back to yet: leaving stops it, and failing goes back and says why. Its
      // command runs before the rows are set, so none aren't kept as its last list.
      if known == nil { model.extensionRunning = cancel }
      openExtension = (command, known ?? .empty, "")
      model.extensionTitle = command.manifest.title
      model.extensionCommand = (command.command.title, command.icon)
      open(.extensionList)
      model.isAwaitingExtension = known == nil
      return DispatchQueue.global(qos: .userInitiated).async {
        let result = ExtensionRunner.list(
          command, query: "", preferences: preferences, path: ScriptRunner.loginPath,
          cancel: cancel
        ) { list in
          DispatchQueue.main.async { [self] in
            // Stopped meanwhile: what it still wrote is dropped.
            guard !cancel.isCancelled else { return }
            // Left meanwhile: with no deadline any more, its command isn't left running.
            guard isOpen(command) else { return cancel.cancel() }
            keepRunning(cancel)
            // Still on it, the same row selected.
            if list != openExtension?.list {
              openExtension = (command, list, "")
              refreshRows(selecting: model.selected?.id)
            }
          }
        }
        DispatchQueue.main.async { [weak self] in
          guard let self else { return }
          let left = extensionEnded(cancel, command, result)
          // Its last answer is its list, shown or not.
          if case .success(let list) = result { lastLists[key] = list }
          // One that never answered says how it failed where it was asked.
          guard !left, case .failure(let failure) = result, failure != .cancelled,
            isOpen(command)
          else { return }
          HUD.show("\(command.manifest.title): \(failure.message)", .failed)
        }
      }
    }
    if case .extensionRun(let key, let run, let confirmed) = action {
      return runExtension(action: run, of: key, confirmed: confirmed)
    }
    if action == .run(.createQuicklink) {
      putBackSetAside()
      // A new one left half typed stays, as Raycast's drafts do; an edit left open doesn't.
      if model.quicklinkDraft.original != nil { model.quicklinkDraft = QuicklinkDraft() }
      model.quicklinkDraft.fromList = panel.isVisible && model.mode == .quicklinks
      if model.quicklinkDraft.fromList {
        model.mode = .quicklinkForm
        return update("")
      }
      return open(.quicklinkForm)
    }
    if case .editQuicklink(let index, let name) = action {
      model.menu = nil
      guard quicklinks.indices.contains(index), quicklinks[index].name == name else {
        return NSSound.beep()
      }
      let link = quicklinks[index]
      model.quicklinkDraft = QuicklinkDraft(
        link: link.url, name: link.name, keyword: link.keyword ?? "", original: (index, name),
        fromList: true)
      model.mode = .quicklinkForm
      return update("")
    }
    if case .duplicateQuicklink(let index, let name) = action {
      model.menu = nil
      guard quicklinks.indices.contains(index), quicklinks[index].name == name else {
        return NSSound.beep()
      }
      putBackSetAside()
      // Create Quicklink's own draft waits behind the copy, as behind Save as Quicklink.
      setDraftsAside()
      model.quicklinkDraft = QuicklinkDraft(
        link: quicklinks[index].url, name: "\(name) Copy", fromList: true)
      model.mode = .quicklinkForm
      return update("")
    }
    if case .deleteAllQuicklinks(let confirmed) = action {
      model.menu = nil
      guard confirmed else {
        // Always asked: every Quicklink goes, with no undo.
        model.confirmation = Confirmation(
          icon: .command(.searchQuicklinks), title: "Delete All Quicklinks?",
          message: "Every Quicklink is deleted. This can't be undone.", confirmTitle: "Delete All",
          action: .deleteAllQuicklinks(confirmed: true))
        return
      }
      model.confirmation = nil
      if !editSettings({ $0.config.quicklinks = [] }) { NSSound.beep() }
      return refreshRows(selecting: nil)
    }
    if case .deleteQuicklink(let index, let name, let confirmed) = action {
      model.menu = nil
      guard quicklinks.indices.contains(index), quicklinks[index].name == name else {
        return NSSound.beep()
      }
      guard confirmed || !warnsBeforeDeletingQuicklinks else {
        // Asked first, as Raycast does: a deleted Quicklink has no undo.
        model.confirmation = Confirmation(
          icon: .command(.searchQuicklinks), title: "Delete “\(name)”?",
          message: "Warning: this can't be undone.", confirmTitle: "Delete",
          action: .deleteQuicklink(index: index, name: name, confirmed: true))
        return
      }
      model.confirmation = nil
      let saved = editSettings { settings in
        // Only the Quicklink that was shown, never one that took its place.
        guard settings.config.quicklinks.indices.contains(index),
          settings.config.quicklinks[index].name == name
        else { return }
        settings.config.quicklinks.remove(at: index)
      }
      if !saved { NSSound.beep() }
      return refreshRows(selecting: nil)
    }
    if action == .run(.searchEmoji) {
      if emojiCatalog == nil {
        guard
          let url = Bundle.main.url(
            forResource: "emoji", withExtension: "json", subdirectory: "Emoji"),
          let catalog = try? EmojiCatalog(data: Data(contentsOf: url))
        else { return onError("Ripcord's emoji list is missing; build the app with build-app.sh.") }
        emojiCatalog = catalog
        model.emojiGroups = catalog.groups
      }
      return open(.emoji)
    }
    if case .pasteText(let text) = action {
      model.menu = nil
      return paste(text, copyOnly: false)
    }
    if case .setQuery(let text) = action {
      return update(text)
    }
    if case .emoji(let shown, let base, let how) = action {
      model.menu = nil
      do { try emojiHistory.use(base) } catch { onError(error.localizedDescription) }
      guard how == .pasteKeepingOpen else { return paste(shown, copyOnly: how == .copy) }
      // The panel gives the key back for the paste, then comes back where it was.
      paste(shown, copyOnly: false, keepingMode: true)
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
        self?.show(resuming: true)
      }
      return
    }
    if case .emojiSkinToneMenu(let character, let how) = action, let emojiCatalog {
      model.menu = OpenMenu(
        title: how == .copy ? "Copy with Skin Tone" : "Paste with Skin Tone",
        items: Search.skinToneMenu(for: character, how, catalog: emojiCatalog), isRoot: false)
      return
    }
    if case .togglePinnedEmoji(let character) = action {
      model.menu = nil
      let pinned = !emojiHistory.pinned.contains(character)
      do { try emojiHistory.togglePin(character) } catch { onError(error.localizedDescription) }
      showToast("\(pinned ? "Pinned" : "Unpinned") \(character)")
      // The Pinned section moves the grid; the selection goes with the emoji.
      return refreshRows(
        selecting: pinned ? "emoji:Pinned:\(character)" : model.selected?.id)
    }
    if case .resetEmojiRanking(let character) = action {
      model.menu = nil
      do { try emojiHistory.forget(character) } catch { onError(error.localizedDescription) }
      return refreshRows(selecting: nil)
    }
    if case .toggleFavorite(let key) = action {
      model.menu = nil
      if !editSettings({
        $0.config.favorites = Search.togglingFavorite(key, in: $0.config.favorites)
      }) {
        NSSound.beep()
      }
      return select(itemKey: key)
    }
    if case .resetRanking(let key) = action {
      model.menu = nil
      editRanking { $0.reset(key) }
      return refreshRows()
    }
    if case .moveFavorite(let key, let other) = action {
      model.menu = nil
      if !editSettings({
        $0.config.favorites = Search.swappingFavorite(key, with: other, in: $0.config.favorites)
      }) {
        NSSound.beep()
      }
      return select(itemKey: key)
    }
    if case .runScript(let path) = action {
      model.menu = nil
      return runScript(path)
    }
    if case .openDraft(.snippet) = action { return perform(.run(.createSnippet)) }
    if case .discardFormDraft(let key) = action {
      model.menu = nil
      dropFormDraft(key)
      // The form kept to come back to goes too, or opening the command would bring it back.
      if openForm?.command.settingsKey == key, openForm?.list == nil {
        openForm = nil
        model.extensionForm = nil
        model.extensionFormValues = [:]
      }
      return refreshRows(selecting: nil)
    }
    if case .discardDraft(.snippet) = action {
      model.menu = nil
      saveDrafts { drafts in
        drafts.snippet = nil
        drafts.snippetTags = nil
      }
      // The form's own copy goes too, or opening the command would bring it back.
      if model.formSource == nil {
        model.draft = Snippet(name: "", text: "")
        model.tagsText = ""
      }
      return refreshRows(selecting: model.selected?.id)
    }
    if case .submenu(let title, let items) = action {
      model.menu = OpenMenu(title: title, items: items, isRoot: false)
      return
    }
    if case .saveAsSnippet(let text) = action { return saveAsSnippet(text) }
    if action == .run(.createSnippet) { return edit(nil) }
    if action == .run(.searchNotes) {
      notes = noteStore.list()
      return open(.notes)
    }
    if case .copyNoteAsMenu(let text) = action {
      model.menu = OpenMenu(
        title: "Copy Note As", items: Search.copyNoteAsMenu(for: text), isRoot: false)
      return
    }
    if case .duplicateNote(let url) = action {
      model.menu = nil
      // An empty note would be a copy that's never written.
      guard let note = noteStore.read(url), !note.text.isEmpty else { return NSSound.beep() }
      do {
        let copy = try noteStore.duplicate(note)
        notes = noteStore.list()
        return perform(.openNote(copy.url))
      } catch {
        return onError(error.localizedDescription)
      }
    }
    if case .deleteAllNotes(let confirmed) = action {
      model.menu = nil
      guard confirmed else {
        // Always asked: every note goes, though to the Trash.
        model.confirmation = Confirmation(
          icon: .command(.searchNotes), title: "Delete All Notes?",
          message: "Every note is moved to the Trash.", confirmTitle: "Delete All",
          action: .deleteAllNotes(confirmed: true))
        return
      }
      model.confirmation = nil
      // All moved first, then the window told, so it lets go of its note once, with no Undo
      // for a single one; those moved before a failure are still told.
      let (moved, error) = noteStore.trashAll()
      for (url, trashed) in moved { onNotes(.deleted(url, trashed: trashed)) }
      if let error { onError(error.localizedDescription) }
      notes = noteStore.list()
      return refreshRows(selecting: nil)
    }
    if case .deleteNote(let url) = action {
      let id = model.selected?.id
      model.menu = nil
      do {
        let trashed = try noteStore.read(url).flatMap { try noteStore.trash($0) }
        onNotes(.deleted(url, trashed: trashed))
      } catch {
        onError(error.localizedDescription)
      }
      notes = noteStore.list()
      return refreshRows(selecting: id)
    }
    if case .clip(let id, let clipAction) = action { return perform(clipAction, on: id) }
    if case .snippet(let index, let snippetAction) = action {
      return perform(snippetAction, on: index)
    }
    // Set Volume asks for a level, as Raycast's does: its title in the field, the level after.
    if case .system(.setVolume, _) = action {
      closeEditor(backToMenu: false)
      if !panel.isVisible { show() }
      model.mode = .root
      return update(SystemAction.setVolume.title + " ")
    }
    if case .setVolume(let percent) = action {
      hide()
      if let message = SystemActions.setVolume(percent: percent) { HUD.show(message, .failed) }
      return
    }
    if case .system(let system, let confirmed) = action {
      return perform(system, confirmed: confirmed)
    }
    if case .window(let layout) = action {
      // The window in front now: the panel never activates Ripcord, so it's still the user's.
      let frontmost = NSWorkspace.shared.frontmostApplication
      if panel.isVisible { hide() }
      if let message = windows.apply(layout, to: frontmost) { onError(message) }
      return
    }
    // Open Settings while the panel still holds the key press, so macOS treats it as the
    // user's request to bring Ripcord forward.
    if action == .run(.settings) { onOpenSettings() }
    if case .configureMenu(let key) = action {
      model.menu = OpenMenu(
        title: key.hasPrefix("quicklink:") ? "Configure Quicklink" : "Configure Command",
        items: MenuAction.configureMenu(key, settings: itemSettings(key)),
        isRoot: false)
      return
    }
    if let delete = deletion(action) {
      // Read first: saving re-reads the settings, which starts the list over at its first row.
      let id = model.selected?.id
      model.menu = nil
      if !editSettings(delete) { NSSound.beep() }
      return refreshRows(selecting: id)
    }
    switch action {
    case .setHotkey(let key): return openEditor(.hotkey, for: key)
    case .setAlias(let key): return openEditor(.alias, for: key)
    case .configure(let key): onConfigure(key)
    default: break
    }
    hide()
    switch action {
    case .open(let url):
      // Not the call that waits for Launch Services: an app slow to launch would hold the main
      // thread, and the panel ordered out above wouldn't leave the screen until it returned.
      NSWorkspace.shared.open(url, configuration: .init()) { _, error in
        if error != nil { DispatchQueue.main.async { NSSound.beep() } }
      }
    case .copy(let text):
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(text, forType: .string)
      // Signed as Ripcord's, by the nspasteboard.org convention, so the history credits it.
      NSPasteboard.general.setString(
        Bundle.main.bundleIdentifier ?? "", forType: .init("org.nspasteboard.source"))
    case .reveal(let url):
      NSWorkspace.shared.activateFileViewerSelecting([url])
    case .controlApp(let key, let control):
      self.control(key, control)
    case .showInfo(let url):
      // Finder's own Show Info service: no Apple Events, so no Automation prompt.
      let board = NSPasteboard(name: .init("io.github.meltin.ripcord.show-info"))
      board.clearContents()
      board.writeObjects([url as NSURL])
      if !NSPerformService("Finder/Show Info", board) { NSSound.beep() }
    case .run(.settings), .configure, .configureMenu, .setHotkey, .setAlias, .deleteHotkey,
      .deleteAlias, .disableCommand, .pasteText, .setQuery:
      break  // Opened, saved or pasted before hide(), above.
    case .openWith(let url, let app):
      NSWorkspace.shared.open([url], withApplicationAt: app, configuration: .init()) { _, error in
        if error != nil { DispatchQueue.main.async { NSSound.beep() } }
      }
    case .run(.exportSnippets):
      onExportSnippets()
    case .run(.ripcordNotes):
      onNotes(.toggle)
    case .run(.createNote):
      onNotes(.create)
    case .openNote(let url):
      onNotes(.open(url))
    case .run(.importSnippets):
      onImportSnippets()
    case .run(.importQuicklinks):
      onImportQuicklinks()
    case .run(.exportQuicklinks):
      onExportQuicklinks()
    case .startBackground(let key, let arguments):
      // The panel has closed, as for a `run` command: the run isn't the list's to stop.
      guard
        let command = extensions.first(where: {
          $0.settingsKey == key && $0.command.mode == "background"
        }), isOn(command)
      else { return NSSound.beep() }
      backgrounds.start(
        command, arguments: arguments,
        preferences: extensionPreferences[command.manifest.name] ?? [:])
    case .stopBackground(let key):
      guard let status = backgrounds.statuses.first(where: { $0.key == key }) else {
        return NSSound.beep()
      }
      backgrounds.stop(key)
      HUD.show("Stopped \(status.command)", .off)
    case .run(.resetWindowPosition), .run(.clipboardHistory), .run(.searchSnippets),
      .run(.runningApplications),
      .run(.searchFiles), .searchFiles, .searchSnippets,
      .run(.searchQuicklinks), .run(.createQuicklink), .editQuicklink, .deleteQuicklink,
      .duplicateQuicklink, .deleteAllQuicklinks,
      .run(.searchScriptCommands), .setVolume,
      .run(.searchEmoji), .emoji, .emojiSkinToneMenu, .togglePinnedEmoji, .resetEmojiRanking,
      .toggleFavorite,
      .openDraft, .discardDraft, .discardFormDraft, .runScript, .openExtension, .extensionAlternate,
      .extensionRun,
      .store, .run(.store),
      .run(.searchNotes), .deleteNote,
      .copyNoteAsMenu,
      .duplicateNote, .deleteAllNotes,
      .moveFavorite, .resetRanking,
      .submenu, .saveAsSnippet,
      .run(.createSnippet), .clip, .snippet, .system, .window:
      break  // Handled above, without hiding the panel.
    case .run(.checkForUpdates):
      onCheckForUpdates()
    case .pick:
      break  // Handled above, before hide() would cancel it.
    case .run(.quit):
      NSApp.terminate(nil)
    }
  }

  /// Asks first for one with a warning, over the panel (opened for it when a hotkey ran it);
  /// otherwise hides the panel and runs it in the app the user was in.
  private func perform(_ action: SystemAction, confirmed: Bool) {
    if let warning = action.warning, !confirmed, systemActionSettings.asksFirst(action) {
      if !panel.isVisible {
        show()
        openedForQuestion = true
      }
      model.menu = nil
      model.confirmation = Confirmation(
        icon: .system(action), title: "\(action.title)?", message: warning,
        confirmTitle: action.title, action: .system(action, confirmed: true))
      return
    }
    // The app in front now: the panel never activates Ripcord, so it's still the user's.
    let frontmost = NSWorkspace.shared.frontmostApplication
    // From a hotkey with the panel hidden, whatever was left open there stays to come back to.
    if panel.isVisible { hide() }
    if let message = SystemActions.run(
      action, frontmost: frontmost, settings: systemActionSettings,
      report: { [weak self] in self?.onError($0) })
    {
      onError(message)
    }
  }

  /// Opens Set Hotkey… or Set Alias… over the panel for the selected row.
  private func openEditor(_ kind: ConfigureEditor.Kind, for key: String) {
    guard let selected = model.selected, let settings else { return NSSound.beep() }
    settings.load()
    if let error = settings.loadError { return onError(error) }
    // In a command's own list the setting is the command's, not the clip's or snippet's.
    let row =
      model.mode.command.flatMap { $0.settingsKey == key ? Search.row(for: $0) : nil } ?? selected
    model.menu = nil
    model.configureEditor = ConfigureEditor(
      kind: kind, settingsKey: key, row: row, selectedID: selected.id,
      alias: itemSettings(key)?.alias ?? "",
      hotkey: itemSettings(key)?.hotkey)
    guard kind == .hotkey else { return }
    // Ripcord's hotkeys would fire instead of being recorded.
    settings.onRecordingChange(true)
    settings.recordTaps = DoubleTapDetector()
    hotkeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) {
      [weak self] event in
      self?.record(event, for: key)
      return event.type == .flagsChanged ? event : nil
    }
  }

  /// A key press while Set Hotkey… is open, as Raycast's takes them: Esc goes back, Return
  /// closes, Delete removes the hotkey, and keys with modifiers become the hotkey, shown until
  /// the card closes.
  private func record(_ event: NSEvent, for key: String) {
    guard model.configureEditor?.kind == .hotkey, let settings else { return }
    let modifiers = event.modifierFlags.intersection([.control, .option, .shift, .command])
    if event.type == .flagsChanged {
      // With the device bits (0x207F) that tell the left key from the right.
      model.configureEditor?.modifiers = event.modifierFlags.intersection(
        modifiers.union(NSEvent.ModifierFlags(rawValue: 0x207F)))
      // ⇧⇧ and the like, as Raycast's recorder takes them.
      guard let hotkey = settings.doubleTap(in: event) else { return }
      model.configureEditor?.problem =
        settings.setHotkey(hotkey, for: target(key, in: settings.config.quicklinks))
        ?? settings.loadError
      settings.load()
      model.configureEditor?.hotkey = settings.hotkey(
        of: target(key, in: settings.config.quicklinks))
      return
    }
    settings.recordTaps.keyPressed()
    // Return held from the menu item that opened the card.
    guard !event.isARepeat else { return }
    let bare = modifiers.isEmpty
    switch Int(event.keyCode) {
    case kVK_Escape: return closeEditor(backToMenu: true)
    case kVK_Return where bare: return closeEditor(backToMenu: false)
    case kVK_Delete where bare:
      settings.setHotkey(nil, for: target(key, in: settings.config.quicklinks))
      settings.saveIfChanged()
      model.configureEditor?.problem = settings.loadError
    default:
      model.configureEditor?.problem =
        settings.setHotkey(from: event, for: target(key, in: settings.config.quicklinks))
        ?? settings.loadError
    }
    // As the file holds it, so a save that failed doesn't show as set.
    settings.load()
    model.configureEditor?.hotkey = settings.hotkey(of: target(key, in: settings.config.quicklinks))
  }

  /// Set Hotkey…'s double tap on its next side, saved as Raycast's recorder does on a click; a
  /// side another hotkey holds is passed over to the one after it.
  private func cycleHotkeySide(_ editor: ConfigureEditor) {
    guard let settings, let current = editor.hotkey.flatMap(Hotkey.init) else { return }
    let target = target(editor.settingsKey, in: settings.config.quicklinks)
    var problem: String?
    var next = current.nextSide
    while let candidate = next, candidate != current {
      problem = settings.setHotkey(candidate, for: target)
      if problem == nil { break }
      next = candidate.nextSide
    }
    model.configureEditor?.problem = problem ?? settings.loadError
    settings.load()
    model.configureEditor?.hotkey = settings.hotkey(of: target)
  }

  private func saveAlias(_ editor: ConfigureEditor) {
    let alias = editor.alias.trimmingCharacters(in: .whitespaces)
    if !editSettings({ [self] in
      $0.setAlias(alias, for: target(editor.settingsKey, in: $0.config.quicklinks))
    }) {
      NSSound.beep()
    }
    closeEditor(backToMenu: false)
  }

  /// Closes Set Hotkey… or Set Alias…; Set Hotkey…'s Esc goes back to Configure Command.
  private func closeEditor(backToMenu: Bool) {
    guard let editor = model.configureEditor else { return }
    if let hotkeyMonitor {
      NSEvent.removeMonitor(hotkeyMonitor)
      self.hotkeyMonitor = nil
      // Registers the hotkeys again, the new one included.
      settings?.onRecordingChange(false)
    }
    model.configureEditor = nil
    // Saving re-reads the settings, which starts the list over at its first row.
    refreshRows(selecting: editor.selectedID)
    if backToMenu {
      perform(.configureMenu(editor.settingsKey))
    } else if editor.kind == .alias {
      // The alias field had the focus.
      model.searchFieldID += 1
    }
  }

  /// Saves the form that's open.
  private func saveForm() {
    if model.mode == .extensionForm { return submitExtensionForm() }
    if model.mode == .snippetForm { return saveDraft() }
    if model.mode == .quicklinkForm { return saveQuicklink() }
    if model.mode == .clipForm { return saveClipEdit() }
  }

  /// Create Quicklink's ⌘↵: the Quicklink added, or the one edited changed, then the list on it,
  /// as Raycast shows it after saving.
  private func saveQuicklink() {
    let draft = model.quicklinkDraft
    let name = draft.name.trimmingCharacters(in: .whitespaces)
    let keyword = draft.keyword.trimmingCharacters(in: .whitespaces)
    let editing = draft.original.flatMap { original in
      quicklinks.indices.contains(original.index)
        && quicklinks[original.index].name == original.name
        ? original.index : nil
    }
    if draft.original != nil, editing == nil {
      return onError("That Quicklink changed in Settings meanwhile. Open it from the list again.")
    }
    if let problem = Quicklink.problem(
      name: name, link: draft.link, keyword: keyword, among: quicklinks, editing: editing)
    {
      return onError(problem)
    }
    var link =
      editing.map { quicklinks[$0] }
      ?? Quicklink(name: name, url: "")
    link.name = name
    link.url = draft.link.trimmingCharacters(in: .whitespacesAndNewlines)
    link.keyword = keyword.isEmpty ? nil : keyword
    // Checked again against the settings as saved: Settings may have changed them meanwhile.
    var refused: String?
    let saved = editSettings { settings in
      let current = settings.config.quicklinks
      if let editing, let original = draft.original,
        !(current.indices.contains(editing) && current[editing].name == original.name)
      {
        refused = "That Quicklink changed in Settings meanwhile. Open it from the list again."
        return
      }
      if let problem = Quicklink.problem(
        name: name, link: draft.link, keyword: keyword, among: current, editing: editing)
      {
        refused = problem
        return
      }
      if let editing {
        settings.config.quicklinks[editing] = link
      } else {
        settings.config.quicklinks.append(link)
      }
    }
    if let refused { return onError(refused) }
    guard saved else { return NSSound.beep() }
    model.quicklinkDraft = QuicklinkDraft()
    putBackSetAside()
    if editing == nil { closesOnCancel = false }
    model.mode = .quicklinks
    update("")
    let index = editing ?? quicklinks.firstIndex { $0.name == name }
    refreshRows(selecting: index.map { "quicklink-list:\($0)" })
  }

  /// Where a row's key keeps its alias, hotkey and switch: a Quicklink's on the Quicklink, found
  /// by its row's key in `links` (the list being changed); anything else's under `items`.
  private func target(_ key: String, in links: [Quicklink]) -> HotkeyTarget {
    links.firstIndex { $0.rowID == key }.map(HotkeyTarget.quicklink) ?? .item(key)
  }

  /// A row's alias and hotkey, a Quicklink's keyword as its alias.
  private func itemSettings(_ key: String) -> ItemSettings? {
    guard case .quicklink(let index) = target(key, in: quicklinks) else { return items[key] }
    return ItemSettings(alias: quicklinks[index].keyword, hotkey: quicklinks[index].hotkey)
  }

  /// Delete Hotkey and Delete Alias, as changes to the settings; nil for any other action.
  private func deletion(_ action: SearchResult.Action) -> ((SettingsModel) -> Void)? {
    switch action {
    case .deleteHotkey(let key):
      { [self] in $0.setHotkey(nil, for: target(key, in: $0.config.quicklinks)) }
    case .deleteAlias(let key):
      { [self] in $0.setAlias("", for: target(key, in: $0.config.quicklinks)) }
    case .disableCommand(let key):
      { [self] in $0.setEnabled(false, for: target(key, in: $0.config.quicklinks)) }
    default: nil
    }
  }

  /// Opens a command's own list, from its row or its hotkey.
  private func open(_ mode: LauncherMode, toggles: Bool = true) {
    // Another command's list in its place cancels a pick.
    if mode != .pick { finishPick(nil) }
    // A form left for another command's list keeps what was typed.
    if model.mode != mode { stashDraft() }
    putBackSetAside()
    // A command's hotkey would change the list under Set Alias…'s card.
    closeEditor(backToMenu: false)
    // Its hotkey closes its own list, as the launcher hotkey closes the panel.
    if toggles, panel.isVisible, model.mode == mode { return hide() }
    closesOnCancel = !panel.isVisible
    guard panel.isVisible else { return show(mode) }
    model.mode = mode
    update("")
  }

  // MARK: Store

  private func storeIcon(_ name: String) -> URL? {
    // The app it's for, as an installed extension's icon is.
    if let app = storeEntries.first(where: { $0.name == name })?.app,
      let url = ExtensionCommand.appURL(app)
    {
      return url
    }
    let url = Self.storeIcons.appending(path: "\(name).png")
    return FileManager.default.fileExists(atPath: url.path) ? url : nil
  }

  private func refreshInstalled() {
    storeInstalled = Dictionary(
      InstalledExtension.scan(ExtensionCommand.root()).map { ($0.id, $0.manifest.version ?? "") },
      uniquingKeysWith: { first, _ in first })
  }

  /// Opens the Store's list at once, with the index kept from the last time, and fetches it and
  /// the icons afresh behind it; only now is anything fetched, so the root search never waits on
  /// the network. With nothing kept, the list loads first.
  private func openStore() {
    let kept = Store.kept(at: Self.storeIndex)
    storeEntries = kept ?? []
    storeQuery = ""
    model.storeFilter = nil
    refreshInstalled()
    model.storeStatus = kept == nil ? .loading : .ready
    open(.store)
    Task { [weak self] in
      do {
        let entries = try await Self.fetchStoreIndex()
        // Rows don't wait for icons: one without its icon yet has the plain tile.
        self?.showStore(entries)
        await Self.fetchStoreIcons(of: entries)
        self?.showStore(entries)
      } catch {
        let reason = (error as? Store.Failure)?.message ?? error.localizedDescription
        guard let self, model.mode == .store || model.mode == .storeDetail else { return }
        // The kept list stays, as it was listed; only with none is the failure the list's.
        guard kept == nil else {
          return HUD.show("Couldn't refresh the Store: \(reason)", .failed)
        }
        model.storeStatus = .failed(reason)
        if model.mode == .store { refreshRows() }
      }
    }
  }

  /// Lists `entries`, the index just fetched, or draws their icons just fetched, in place: the
  /// row selected stays, and details shown are of the entry as it is now.
  private func showStore(_ entries: [Store.Entry]) {
    guard model.mode == .store || model.mode == .storeDetail else { return }
    storeEntries = entries
    model.storeStatus = .ready
    if model.mode == .store { return refreshRows(selecting: model.selected?.id) }
    if let name = model.storeDetail?.entry.name,
      let entry = entries.first(where: { $0.name == name })
    {
      model.storeDetail = StoreDetail(
        entry: entry, installed: storeInstalled[name], icon: storeIcon(name))
      refreshRows()
    }
  }

  /// The Store's index, fetched afresh, and kept for the Store's next opening.
  private static func fetchStoreIndex() async throws -> [Store.Entry] {
    let request = URLRequest(
      url: Store.indexURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
    let (data, response) = try await URLSession.shared.data(for: request)
    guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Store.Failure.badIndex }
    let entries = try Store.entries(from: data)
    Store.keep(data, at: storeIndex)
    return entries
  }

  /// Each entry's icon, fetched at once into the cache the Store's rows and details draw from.
  private static func fetchStoreIcons(of entries: [Store.Entry]) async {
    let folder = storeIcons
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    await withTaskGroup(of: Void.self) { group in
      for entry in entries {
        group.addTask {
          guard let url = entry.iconURL,
            let (icon, response) = try? await URLSession.shared.data(from: url),
            (response as? HTTPURLResponse)?.statusCode == 200, icon.count < 1_000_000
          else { return }
          // Whole or not at all: a row may be reading the one there.
          try? icon.write(to: folder.appending(path: "\(entry.name).png"), options: .atomic)
        }
      }
    }
  }

  /// The onboarding's Extensions page: the Store's entries with their icons, those for an app
  /// only with the app installed; or why the Store couldn't be read.
  func offeredExtensions() async -> Result<[(entry: Store.Entry, icon: URL?)], Store.Failure> {
    do {
      let entries = Store.offered(try await Self.fetchStoreIndex()) {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil
      }
      await Self.fetchStoreIcons(of: entries)
      return .success(
        entries.map { ($0, $0.app.flatMap(ExtensionCommand.appURL) ?? storeIcon($0.name)) })
    } catch let failure as Store.Failure {
      return .failure(failure)
    } catch {
      return .failure(.badIndex)
    }
  }

  /// Installs `entries`, as the onboarding's Extensions page asks once its checks are set;
  /// answers the titles that couldn't be.
  func install(_ entries: [Store.Entry]) async -> [String] {
    refreshInstalled()
    let pending = Store.pending(entries, installed: storeInstalled)
    guard !pending.isEmpty else { return [] }
    let failed: [String]
    do {
      // One download for them all.
      let archive = try await Self.downloadArchive()
      defer { try? FileManager.default.removeItem(at: archive) }
      // An update's cleanup is in the folder about to be replaced.
      for entry in pending { backgrounds.stop(extension: entry.name) }
      // Unpacked by tar, off the main thread.
      failed = await Task.detached {
        pending.filter {
          (try? Store.install($0, archive: archive, into: ExtensionCommand.root())) == nil
        }.map(\.title)
      }.value
    } catch {
      failed = pending.map(\.title)
    }
    refreshInstalled()
    rescanScripts()
    return failed
  }

  /// Downloads the extensions repository's archive to a temporary file, the caller's to remove.
  private static func downloadArchive() async throws -> URL {
    let request = URLRequest(
      url: Store.archiveURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
    let (archive, response) = try await URLSession.shared.download(for: request)
    guard (response as? HTTPURLResponse)?.statusCode == 200 else {
      try? FileManager.default.removeItem(at: archive)
      throw Store.Failure.notInArchive
    }
    return archive
  }

  /// Downloads the extensions repository and installs `entry` from it, off the main thread.
  /// What it runs in the background is stopped first, its cleanup being in the folder replaced.
  private static func downloadAndInstall(
    _ entry: Store.Entry, stopping backgrounds: BackgroundCommands
  ) async throws {
    let archive = try await downloadArchive()
    defer { try? FileManager.default.removeItem(at: archive) }
    backgrounds.stop(extension: entry.name)
    // Unpacked by tar, off the main thread.
    try await Task.detached {
      _ = try Store.install(entry, archive: archive, into: ExtensionCommand.root())
    }.value
  }

  /// The Store's question before installing or updating: what the extension declares.
  private static func installQuestion(
    title: String, permissions: [String], updating: Bool, action: SearchResult.Action
  ) -> Confirmation {
    let declared =
      permissions.isEmpty
      ? "It declares no permissions."
      : "It declares: \(permissions.joined(separator: ", "))."
    return Confirmation(
      icon: .command(.store),
      title: updating ? "Update “\(title)”?" : "Install “\(title)”?",
      message: declared + " Nothing in it runs until you use one of its commands.",
      confirmTitle: updating ? "Update" : "Install", action: action, isDestructive: false)
  }

  private static func uninstallQuestion(title: String, action: SearchResult.Action) -> Confirmation
  {
    Confirmation(
      icon: .command(.store), title: "Uninstall “\(title)”?",
      message: "Its folder moves to the Trash; a linked one loses only its link.",
      confirmTitle: "Uninstall", action: action)
  }

  private func store(_ action: StoreAction) {
    switch action {
    case .details(let name):
      guard let entry = storeEntries.first(where: { $0.name == name }) else {
        return NSSound.beep()
      }
      storeQuery = model.query
      model.storeDetail = StoreDetail(
        entry: entry, installed: storeInstalled[name], icon: storeIcon(name))
      model.mode = .storeDetail
      update("")
    case .viewSource(let name):
      guard let url = storeEntries.first(where: { $0.name == name })?.sourceURL else {
        return NSSound.beep()
      }
      hide()
      NSWorkspace.shared.open(url)
    case .install(let name):
      guard let entry = storeEntries.first(where: { $0.name == name }) else {
        return NSSound.beep()
      }
      // One at a time: a second Return during the download would trash the copy just installed.
      guard installing.insert(name).inserted else { return NSSound.beep() }
      let updating = storeInstalled[name] != nil
      // No question, as Raycast's Store asks none: the details it's installed from list
      // what it declares, and nothing in it runs until one of its commands is used.
      model.menu = nil
      model.confirmation = nil
      HUD.show(updating ? "Updating \(entry.title)…" : "Installing \(entry.title)…")
      Task { [weak self, backgrounds] in
        do {
          try await Self.downloadAndInstall(entry, stopping: backgrounds)
          HUD.show(updating ? "Updated \(entry.title)" : "Installed \(entry.title)", .on)
        } catch let failure as Store.Failure {
          HUD.show("\(entry.title): \(failure.message)", .failed)
        } catch {
          HUD.show("\(entry.title): \(error.localizedDescription)", .failed)
        }
        self?.installing.remove(name)
        self?.storeChanged(name)
      }
    case .uninstall(let name, let confirmed):
      guard
        let installed = InstalledExtension.scan(ExtensionCommand.root()).first(where: {
          $0.id == name
        })
      else { return NSSound.beep() }
      guard confirmed else {
        model.menu = nil
        model.confirmation = Self.uninstallQuestion(
          title: installed.manifest.title, action: .store(.uninstall(name, confirmed: true)))
        return
      }
      model.confirmation = nil
      backgrounds.stop(extension: name)
      do {
        try ExtensionCommand.uninstall(installed.folder)
        HUD.show("Uninstalled \(installed.manifest.title)", .on)
      } catch {
        HUD.show("\(installed.manifest.title): \(error.localizedDescription)", .failed)
      }
      storeChanged(name)
    }
  }

  /// After an install, update or uninstall: what's installed is read again, and the list or
  /// details shown say so.
  private func storeChanged(_ name: String) {
    refreshInstalled()
    rescanScripts()
    if model.mode == .storeDetail, let detail = model.storeDetail, detail.entry.name == name {
      model.storeDetail = StoreDetail(
        entry: detail.entry, installed: storeInstalled[name], icon: detail.icon)
    }
    if model.mode == .store || model.mode == .storeDetail { refreshRows() }
  }

  /// An edit goes back to Search Snippets, where it started; anything else to the root search.
  private func goBack() {
    if model.mode == .clipForm { return leaveClipForm() }
    // Where a borrowed form goes back to, read before its own draft is put back in its place.
    if let list = model.returnsTo, model.mode.isForm {
      putBackSetAside()
      model.mode = list
      return update(model.returnQuery)
    }
    if model.mode == .storeDetail {
      let name = model.storeDetail?.entry.name
      model.mode = .store
      update(storeQuery)
      return refreshRows(selecting: name.map { "store:\($0)" })
    }
    // A form a row's action opened goes back to its list, as it was searched, on that row.
    if model.mode == .extensionForm, let list = openForm?.list {
      model.mode = .extensionList
      update(list.query)
      return refreshRows(selecting: list.row)
    }
    let quicklinkDraft = model.quicklinkDraft
    stashDraft()
    model.isPickingIcon = false
    if model.mode == .quicklinkForm {
      let editing = quicklinkDraft.original
      model.mode = quicklinkDraft.fromList ? .quicklinks : .root
      update("")
      return refreshRows(selecting: editing.map { "quicklink-list:\($0.index)" })
    }
    let source = model.mode == .snippetForm ? model.formSource : nil
    model.mode = source == nil ? .root : .snippets
    update("")
    if let source { refreshRows(selecting: "snippet:\(source)") }
  }

  /// Opens the form on a new snippet, or on the one at `index`.
  /// A new snippet's draft survives the panel closing, as when clicking another app to copy
  /// something into it; it's cleared once saved.
  private func edit(_ index: Int?, duplicate: Bool = false) {
    model.isPickingIcon = false
    putBackSetAside()
    let draftIsNew = model.formSource == nil
    let source = index.flatMap { snippets.indices.contains($0) ? $0 : nil }
    model.formSource = source
    model.editing = duplicate ? nil : source
    model.editingOriginal = model.editing.map { snippets[$0] }
    if let source {
      let snippet = snippets[source]
      model.draft = snippet
      // A copy gets its own name, and no keyword, which belongs to the original alone.
      if duplicate {
        model.draft.name = "\(snippet.name) Copy"
        model.draft.keyword = nil
      }
      model.tagsText = (snippet.tags ?? []).joined(separator: ", ")
    } else if !draftIsNew {
      model.draft = Snippet(name: "", text: "")
      model.tagsText = ""
    }
    // Create Snippet with nothing typed since launch picks up the draft left last time; not
    // when it's open already, where its hotkey closes it and an emptied form stays empty.
    if index == nil, !snippetStarted, !(panel.isVisible && model.mode == .snippetForm),
      let saved = draftStore.drafts.snippet
    {
      model.draft = saved
      model.tagsText = draftStore.drafts.snippetTags ?? ""
    }
    if index != nil {
      model.mode = .snippetForm
      return update("")
    }
    open(.snippetForm)
  }

  /// Saves the form, then shows the snippet in Search Snippets. A name and text are required.
  private func saveDraft() {
    let draft = Snippet(
      name: model.draft.name.trimmingCharacters(in: .whitespacesAndNewlines),
      text: model.draft.text,
      keyword: model.draft.keyword?.trimmingCharacters(in: .whitespaces).nilIfEmpty,
      icon: model.draft.icon, tags: Snippet.tags(from: model.tagsText))
    guard !draft.name.isEmpty, !draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    else { return NSSound.beep() }
    let editing = model.editing.flatMap { index in model.editingOriginal.map { (index, $0) } }
    var index = 0
    let saved = editSnippets { current in
      guard let (at, original) = editing else {
        index = current.count
        return current + [draft]
      }
      // The file may have changed since the list was read; never overwrite another snippet.
      guard current.indices.contains(at), current[at] == original else { return nil }
      index = at
      return current.enumerated().map { $0.offset == at ? draft : $0.element }
    }
    guard saved else { return NSSound.beep() }
    // A Save as form's save leaves Create Snippet's own draft alone.
    if editing == nil, model.formSource == nil, model.returnsTo == nil {
      saveDrafts { drafts in
        drafts.snippet = nil
        drafts.snippetTags = nil
      }
    }
    model.draft = Snippet(name: "", text: "")
    model.tagsText = ""
    model.editing = nil
    model.editingOriginal = nil
    model.formSource = nil
    model.isPickingIcon = false
    putBackSetAside()
    // A filter that would hide the saved snippet is dropped.
    if let tag = model.snippetTag, draft.tags?.contains(tag) != true { model.snippetTag = nil }
    model.mode = .snippets
    update("")
    refreshRows(selecting: "snippet:\(index)")
  }

  private func perform(_ action: SearchResult.SnippetAction, on index: Int) {
    guard snippets.indices.contains(index) else { return NSSound.beep() }
    switch action {
    case .paste, .copy: paste(snippets[index].text, copyOnly: action == .copy)
    case .edit: edit(index)
    case .duplicate: edit(index, duplicate: true)
    case .delete:
      // Asked first, as Raycast does by default: a deleted snippet has no undo.
      guard warnsBeforeDeletingSnippets else { return perform(.confirmDelete, on: index) }
      model.menu = nil
      model.confirmation = Confirmation(
        icon: .command(.searchSnippets), title: "Delete “\(snippets[index].name)”?",
        message: "Warning: this can't be undone.",
        confirmTitle: "Delete", action: .snippet(index, .confirmDelete))
    case .confirmDelete:
      model.menu = nil
      let original = snippets[index]
      let saved = editSnippets { current in
        // As in saveDraft: only the snippet that was shown, never one that took its place.
        guard current.indices.contains(index), current[index] == original else { return nil }
        return current.enumerated().filter { $0.offset != index }.map(\.element)
      }
      if !saved { NSSound.beep() }
    case .export:
      let snippet = snippets[index]
      hide()
      NSApp.activate()
      let panel = NSSavePanel()
      panel.nameFieldStringValue = "\(snippet.name).json"
      panel.allowedContentTypes = [.json]
      guard panel.runModal() == .OK, let url = panel.url else { return }
      do {
        try Snippet.exportData([snippet]).write(to: url, options: .atomic)
      } catch {
        onError("Couldn't export the snippet: \(error.localizedDescription)")
      }
    case .deleteAll:
      // Asked even with Show Warning Before Deleting Snippets off: every snippet goes.
      model.menu = nil
      model.confirmation = Confirmation(
        icon: .command(.searchSnippets), title: "Delete All Snippets?",
        message: "Every snippet is deleted. This can't be undone.",
        confirmTitle: "Delete All", action: .snippet(index, .confirmDeleteAll))
    case .confirmDeleteAll:
      model.menu = nil
      if !editSnippets({ _ in [] }) { NSSound.beep() }
    }
  }

  /// Paste borrows the pasteboard and puts back what the user had copied; Copy replaces it.
  private func paste(_ text: String, copyOnly: Bool, keepingMode: Bool = false) {
    guard copyOnly else {
      hide(keepingMode: keepingMode)
      // After the panel has given the key back to the app being pasted into.
      return clipboard.pasteSnippet(text, after: 0.05)
    }
    let copied = NSPasteboard.general.string(forType: .string) ?? ""
    let expansion = Snippet.expand(text, values: Snippet.values(at: .now), clipboard: copied)
    let concealed = clipboard.isConcealed && text.contains("{clipboard}")
    let written = clipboard.write(expansion.text, transient: false, concealed: concealed)
    hide(keepingMode: keepingMode)
    if !written { NSSound.beep() }
  }

  /// Whether a snippet keyword typed in the panel expands: not in Search Snippets or the
  /// snippet form, where a keyword is typed to find or set one, nor while an alias or hotkey is
  /// being set, a menu or dropdown takes the typing, or a confirmation is up.
  var expandsSnippets: Bool {
    model.mode != .snippets && model.mode != .snippetForm && model.configureEditor == nil
      && model.menu == nil && model.argumentMenu == nil && model.confirmation == nil
      && model.argumentDropdown == nil
  }

  /// A snippet whose keyword was typed in another app, pasted there in the keyword's place;
  /// `trailing` is the delimiter kept after it.
  func pasteExpansion(
    _ text: String, trailing: String, timing: SnippetExpansion.ResponseTime
  ) {
    clipboard.pasteSnippet(
      text, trailing: trailing, after: timing.timing.beforePaste,
      restoringAfter: timing.timing.restoreAfter)
  }

  /// `ripcord pick`'s lines, and the command waiting for one of them.
  private var pickItems: [String] = []
  private var pickWaiter: (token: UUID, continuation: CheckedContinuation<ControlResponse, Never>)?

  /// `ripcord pick`: the panel lists `items` and answers with the one chosen, or as cancelled
  /// once the panel hides, another pick comes, or the command goes away (its task cancelled).
  func pick(items: [String], placeholder: String?) async -> ControlResponse {
    guard !items.isEmpty else { return ControlResponse(error: "ripcord: no lines to pick from.") }
    let token = UUID()
    return await withTaskCancellationHandler {
      await withCheckedContinuation { continuation in
        finishPick(nil)
        finishQuestion(false)
        pickWaiter = (token, continuation)
        pickItems = items
        model.pickPlaceholder = placeholder
        if panel.isVisible, model.mode == .pick {
          update("")
        } else {
          open(.pick)
        }
      }
    } onCancel: {
      Task { @MainActor in
        guard self.pickWaiter?.token == token else { return }
        self.hide()
      }
    }
  }

  /// Answers the waiting command with `chosen`, or as cancelled when nil.
  private func finishPick(_ chosen: String?) {
    guard let waiter = pickWaiter else { return }
    pickWaiter = nil
    pickItems = []
    waiter.continuation.resume(
      returning: chosen.map { ControlResponse(output: $0) } ?? ControlResponse(cancelled: true))
  }

  /// A question `ripcord ext` waits on, answered yes or no.
  private var questionWaiter: (token: UUID, continuation: CheckedContinuation<Bool, Never>)?

  /// Asks `question` in the panel, opened for it if hidden, and answers whether it was confirmed:
  /// no once Esc, another question, the panel hiding, or the command going away ends it.
  private func ask(_ question: Confirmation) async -> Bool {
    let token = UUID()
    var question = question
    question.questionToken = token
    return await withTaskCancellationHandler {
      await withCheckedContinuation { continuation in
        finishQuestion(false)
        finishPick(nil)
        questionWaiter = (token, continuation)
        if !panel.isVisible {
          show()
          openedForQuestion = true
        }
        model.menu = nil
        model.confirmation = question
      }
    } onCancel: {
      Task { @MainActor in
        guard self.questionWaiter?.token == token else { return }
        self.finishQuestion(false)
        if self.openedForQuestion { self.hide() }
      }
    }
  }

  /// Answers the waiting question, taking its card away if it's still up.
  private func finishQuestion(_ confirmed: Bool) {
    guard let waiter = questionWaiter else { return }
    questionWaiter = nil
    if let shown = model.confirmation?.questionToken, shown == waiter.token {
      model.confirmation = nil
    }
    waiter.continuation.resume(returning: confirmed)
  }

  /// `ripcord ext list`: each installed extension's name, version and title, a line each.
  func listExtensions() -> ControlResponse {
    let lines = InstalledExtension.scan(ExtensionCommand.root()).map {
      "\($0.id)\t\($0.manifest.version ?? "")\t\($0.manifest.title)"
    }
    return ControlResponse(output: lines.isEmpty ? nil : lines.joined(separator: "\n"))
  }

  /// `ripcord ext install`: the extension in `folder`, copied in once the user says yes.
  func installExtension(folder path: String) async -> ControlResponse {
    let folder = URL(fileURLWithPath: path, isDirectory: true)
    guard let manifest = Store.manifest(in: folder) else {
      return ControlResponse(error: "ripcord: \(Store.Failure.noManifest.message).")
    }
    guard Store.isValidName(manifest.name) else {
      return ControlResponse(error: "ripcord: \(Store.Failure.badName.message).")
    }
    refreshInstalled()
    guard
      await ask(
        Self.installQuestion(
          title: manifest.title, permissions: manifest.permissions ?? [],
          updating: storeInstalled[manifest.name] != nil,
          action: .store(.details(manifest.name))))
    else { return ControlResponse(cancelled: true) }
    // Read again whatever happened: a failure may come after the old folder went to the Trash.
    defer { storeChanged(manifest.name) }
    backgrounds.stop(extension: manifest.name)
    do {
      try await Task.detached {
        _ = try Store.install(folder: folder, into: ExtensionCommand.root())
      }
      .value
    } catch let failure as Store.Failure {
      return ControlResponse(error: "ripcord: \(manifest.name): \(failure.message).")
    } catch {
      return ControlResponse(error: "ripcord: \(manifest.name): \(error.localizedDescription)")
    }
    return ControlResponse(output: "Installed \(manifest.name)")
  }

  /// `ripcord ext update`: the version the Store lists, once the user says yes.
  func updateExtension(name: String) async -> ControlResponse {
    refreshInstalled()
    guard let version = storeInstalled[name] else {
      return ControlResponse(error: "ripcord: \(name) isn't installed.")
    }
    let entries: [Store.Entry]
    do {
      entries = try await Self.fetchStoreIndex()
    } catch let failure as Store.Failure {
      return ControlResponse(error: "ripcord: \(failure.message).")
    } catch {
      return ControlResponse(error: "ripcord: \(error.localizedDescription)")
    }
    guard let entry = entries.first(where: { $0.name == name }) else {
      return ControlResponse(error: "ripcord: \(name) isn't in the Store.")
    }
    guard entry.isNewer(than: version) else {
      return ControlResponse(output: "\(name) is up to date (\(version)).")
    }
    guard
      await ask(
        Self.installQuestion(
          title: entry.title, permissions: entry.permissions, updating: true,
          action: .store(.details(name))))
    else { return ControlResponse(cancelled: true) }
    defer { storeChanged(name) }
    do {
      try await Self.downloadAndInstall(entry, stopping: backgrounds)
    } catch let failure as Store.Failure {
      return ControlResponse(error: "ripcord: \(name): \(failure.message).")
    } catch {
      return ControlResponse(error: "ripcord: \(name): \(error.localizedDescription)")
    }
    return ControlResponse(output: "Updated \(name) to \(entry.version)")
  }

  /// `ripcord ext remove`: what Uninstall does, once the user says yes.
  func removeExtension(name: String) async -> ControlResponse {
    guard
      let installed = InstalledExtension.scan(ExtensionCommand.root()).first(where: {
        $0.id == name
      })
    else { return ControlResponse(error: "ripcord: \(name) isn't installed.") }
    guard
      await ask(
        Self.uninstallQuestion(title: installed.manifest.title, action: .store(.details(name))))
    else { return ControlResponse(cancelled: true) }
    defer { storeChanged(name) }
    backgrounds.stop(extension: name)
    do {
      try ExtensionCommand.uninstall(installed.folder)
    } catch {
      return ControlResponse(error: "ripcord: \(name): \(error.localizedDescription)")
    }
    return ControlResponse(output: "Uninstalled \(name)")
  }

  /// `ripcord open`: the panel, with `query` typed if given; one already open stays open.
  func open(query: String?) {
    if !panel.isVisible { show(.root) }
    if let query { update(query) }
  }

  /// The backdrop setting: "off", a built-in shader's name, or a file in the shaders folder.
  var backdrop = Backdrop.off {
    didSet { if backdrop != oldValue { loadBackdrop() } }
  }
  /// Why the chosen backdrop isn't drawing, for Settings; nil when it is.
  var onBackdropError: (String?) -> Void = { _ in }
  static let shadersFolder = FileManager.default.homeDirectoryForCurrentUser
    .appending(path: ".config/ripcord/shaders")

  /// Reads the chosen shader, again each time the panel shows so a saved edit appears, and
  /// compiles it when its text changed; off, the renderer and its Metal device go.
  func loadBackdrop() {
    let body: String?
    do {
      body = try Backdrop.body(for: backdrop, in: Self.shadersFolder)
    } catch {
      model.backdrop?.fail(error.localizedDescription)
      if model.backdrop == nil { onBackdropError(error.localizedDescription) }
      return
    }
    guard let body else {
      model.backdrop = nil
      return onBackdropError(nil)
    }
    if model.backdrop == nil {
      guard let renderer = BackdropRenderer() else {
        return onBackdropError("This Mac has no Metal device to draw a backdrop with.")
      }
      renderer.onError = { [weak self] message in
        guard let self else { return }
        // Metal calls the source "program_source"; the file's name says which one.
        // The first few lines: a shader with many errors would fill the page.
        onBackdropError(
          message.map {
            $0.replacingOccurrences(of: "program_source", with: backdrop)
              .split(separator: "\n", omittingEmptySubsequences: false).prefix(3)
              .joined(separator: "\n")
          })
      }
      model.backdrop = renderer
    }
    model.backdrop?.load(body)
  }

  /// How long and how many Clipboard History keeps, from the settings.
  var clipboardSettings = ClipboardSettings() {
    didSet {
      clipboard.apply(clipboardSettings)
      LinkPreviews.shared.isEnabled = clipboardSettings.showLinkPreviews
    }
  }

  /// Every entry but the pinned ones gone, from Delete All Entries or Settings' Clear History.
  func clearClipboardHistory() {
    let selected = model.selected?.id
    clipboard.deleteAll()
    if model.mode == .clipboard { refreshRows(selecting: selected) }
  }

  private func perform(_ action: SearchResult.ClipAction, on id: UUID) {
    switch action {
    case .paste, .copy, .pasteOtherFormat, .pasteKeepingOpen:
      // Prefer Pasting as Plain Text leaves the formatting out of a paste, not of a copy;
      // Raycast's other paste does as it doesn't.
      let preferPlain = clipboard.history.settings.preferPlainText
      let plain =
        switch action {
        case .copy: false
        case .pasteOtherFormat: !preferPlain
        default: preferPlain
        }
      let copied = clipboard.copy(id, plain: plain)
      let keepOpen = action == .pasteKeepingOpen
      hide(keepingMode: keepOpen)
      guard copied else { return NSSound.beep() }
      guard action != .copy else { return }
      // After the panel has given the key back to the app being pasted into.
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [clipboard] in
        // Without the permission the item is only copied; say so, as other failures do.
        if !clipboard.pasteIntoFrontmostApp() { NSSound.beep() }
      }
      // Back where it was, as Search Emoji's Paste and Keep Window Open comes back.
      if keepOpen {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
          self?.show(resuming: true)
        }
      }
    case .togglePin, .delete:
      let selected = model.selected?.id
      action == .delete ? clipboard.delete(id) : clipboard.togglePin(id)
      model.menu = nil
      refreshRows(selecting: action == .togglePin ? "clip:\(id)" : selected)
    case .movePin(let other):
      clipboard.swapPins(id, other)
      model.menu = nil
      refreshRows(selecting: "clip:\(id)")
    case .deleteAll:
      // Asked first: the entries have no undo.
      model.menu = nil
      model.confirmation = Confirmation(
        icon: .command(.clipboardHistory), title: "Delete All Entries?",
        message: "Every entry but the pinned ones is deleted. This can't be undone.",
        confirmTitle: "Delete All", action: .clip(id, .confirmDeleteAll))
    case .confirmDeleteAll:
      model.menu = nil
      clearClipboardHistory()
    case .deleteRecentMenu:
      model.menu = OpenMenu(
        title: "Delete Recent Entries", items: SearchResult.deleteRecentMenu(for: id),
        isRoot: false)
    case .deleteRecent(let seconds):
      // Asked first, as Delete All Entries is: the entries have no undo.
      model.menu = nil
      let span =
        SearchResult.deleteRecentMenu(for: id)
        .first { $0.action == .clip(id, .deleteRecent(seconds)) }?.title.lowercased() ?? ""
      model.confirmation = Confirmation(
        icon: .command(.clipboardHistory), title: "Delete Recent Entries?",
        message:
          "Entries copied in the \(span) are deleted, but not the pinned ones. This can't be undone.",
        confirmTitle: "Delete", action: .clip(id, .confirmDeleteRecent(seconds)))
    case .confirmDeleteRecent(let seconds):
      model.menu = nil
      clipboard.deleteRecent(since: .now.addingTimeInterval(-seconds))
      if model.mode == .clipboard { refreshRows() }
    case .saveAsSnippet:
      guard case .text(let text) = clipboard.history.item(id)?.content else { return }
      saveAsSnippet(text)
    case .saveAsQuicklink:
      guard case .text(let text) = clipboard.history.item(id)?.content else { return }
      model.menu = nil
      setDraftsAside()
      model.quicklinkDraft = QuicklinkDraft(
        link: text.trimmingCharacters(in: .whitespacesAndNewlines))
      let from = (model.mode, model.query)
      model.mode = .quicklinkForm
      update("")
      (model.returnsTo, model.returnQuery) = from
    case .saveAsFile:
      saveClipToFile(id)
    case .edit:
      guard case .text(let text) = clipboard.history.item(id)?.content else { return }
      model.menu = nil
      (model.clipEditID, model.clipText) = (id, text)
      let from = (model.mode, model.query)
      model.mode = .clipForm
      update("")
      (model.returnsTo, model.returnQuery) = from
    case .confirmEdit:
      saveClipEdit(confirmed: true)
    }
  }

  /// Edit's ⌘↵: the entry's text changed, then back to the list on it, as Raycast's. An entry
  /// copied with formatting loses it, so that's asked first.
  private func saveClipEdit(confirmed: Bool = false) {
    // Gone while the form was open: deleted, or dropped past the most kept.
    guard let id = model.clipEditID, let item = clipboard.history.item(id),
      case .text(let old) = item.content
    else {
      NSSound.beep()
      return goBack()
    }
    let text = model.clipText
    // Blank or huge text is never kept from a copy, so it isn't saved by an edit either.
    guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      text.utf8.count <= ClipCapture.maxTextBytes
    else { return NSSound.beep() }
    if text != old, item.formatFile != nil, !confirmed {
      model.confirmation = Confirmation(
        icon: .command(.clipboardHistory), title: "Update Content",
        message:
          "You will lose all other formats except for plain text. Are you sure you want to proceed?",
        confirmTitle: "Update", action: .clip(id, .confirmEdit))
      return
    }
    clipboard.setText(text, for: id)
    leaveClipForm()
  }

  /// Out of Edit, saved or not: Clipboard History as it was searched, on the entry. Searched
  /// afresh after the panel hid, which forgets the search.
  private func leaveClipForm() {
    let query = model.returnsTo == nil ? "" : model.returnQuery
    putBackSetAside()
    model.mode = .clipboard
    update(query)
    if let id = model.clipEditID { refreshRows(selecting: "clip:\(id)") }
  }

  /// Create Snippet's form filled with `text`, Esc going back to the list it came from, as
  /// Raycast's Save as Snippet.
  private func saveAsSnippet(_ text: String) {
    model.menu = nil
    setDraftsAside()
    model.isPickingIcon = false
    model.formSource = nil
    model.editing = nil
    model.editingOriginal = nil
    model.draft = Snippet(name: "", text: text)
    model.tagsText = ""
    let from = (model.mode, model.query)
    model.mode = .snippetForm
    update("")
    (model.returnsTo, model.returnQuery) = from
  }

  /// Save as File…: a text entry as a .txt file, an image as its picture, where the save panel
  /// says.
  private func saveClipToFile(_ id: UUID) {
    guard let item = clipboard.history.item(id) else { return }
    let data: Data?
    let name: String
    switch item.content {
    case .text(let text):
      data = Data(text.utf8)
      name = "Clipboard Text.txt"
    case .image:
      let file = clipboard.history.imageURL(of: item)
      data = file.flatMap { try? Data(contentsOf: $0) }
      name =
        (item.name.map { ($0 as NSString).deletingPathExtension } ?? "Image") + "."
        + (file?.pathExtension ?? "png")
    case .files:
      return
    }
    hide()
    NSApp.activate()
    let panel = NSSavePanel()
    panel.nameFieldStringValue = name
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
      guard let data else { throw CocoaError(.fileReadNoSuchFile) }
      try data.write(to: url, options: .atomic)
    } catch {
      onError("Couldn't save the entry: \(error.localizedDescription)")
    }
  }
}

extension String {
  fileprivate var nilIfEmpty: String? { isEmpty ? nil : self }
}
