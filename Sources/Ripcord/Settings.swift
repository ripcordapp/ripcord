import AppKit
import Carbon.HIToolbox
import RipcordCore
import SwiftUI
import os

/// The settings window's copy of config.json; every edit is written straight back to the file.
@MainActor
@Observable
final class SettingsModel {
  let configURL: URL
  var config = Config.default
  /// Set when the file can't be read; editing stays off so the broken file isn't overwritten.
  var loadError: String?
  var onSave: () -> Void = {}
  var onRecordingChange: (Bool) -> Void = { _ in }
  /// A command's settings key whose page the window should turn to, from Configure Command.
  var requestedKey: String?
  /// Hotkeys macOS refused at the last registration, shown on their rows.
  var failedHotkeys: Set<HotkeyTarget> = []
  /// Scanned when the Applications page first appears, so the window costs nothing until then.
  var apps: [AppEntry] = []
  /// The installed extensions, each a page in the sidebar; read as the window opens.
  var extensions: [InstalledExtension] = []

  func rescanExtensions() { extensions = InstalledExtension.scan(ExtensionCommand.root()) }

  /// A preference as set here; nil while it runs with its default.
  func preference(_ name: String, of id: String) -> String? {
    config.extensionPreferences?[id]?[name]
  }

  /// Set empty, a preference goes back to its default; nothing is written while none is set.
  func setPreference(_ value: String, _ name: String, of id: String) {
    var all = config.extensionPreferences ?? [:]
    var own = all[id] ?? [:]
    own[name] = value.isEmpty ? nil : value
    all[id] = own.isEmpty ? nil : own
    config.extensionPreferences = all.isEmpty ? nil : all
  }
  /// Its daily check is a General setting; nil leaves the row out.
  var updater: Updater?
  /// What's typed in the sidebar's "Search settings...".
  var sidebarQuery = ""
  /// Clear History on the Clipboard History page, once confirmed.
  var onClearClipboard: () -> Void = {}
  /// Search Emoji & Symbols' skin tone, kept with the emoji used: 1 lightest to 5 darkest.
  var emojiSkinTone: Int? {
    didSet { if emojiSkinTone != oldValue { onSetEmojiSkinTone(emojiSkinTone) } }
  }
  var onSetEmojiSkinTone: (Int?) -> Void = { _ in }
  /// Why the chosen backdrop shader isn't drawing; nil when it is, or it's off.
  var backdropError: String?
  /// Stops what the extension with this name runs in the background, and waits for its cleanup:
  /// before it's uninstalled, or its permission removed.
  var onStopExtension: (String) -> Void = { _ in }
  /// Bumped as the window opens, so the search field takes the keys every time, not only the
  /// first, when it's first put in the window.
  var sidebarFocusRequest = 0
  /// The one row recording a hotkey; starting another row stops it.
  private(set) var recordingTarget: HotkeyTarget?
  private(set) var recorderMessage: (target: HotkeyTarget, text: String)?
  private var saved = Config.default
  private var keyMonitor: Any?
  /// Both recorders' double taps: this page's and the panel's Set Hotkey….
  var recordTaps = DoubleTapDetector()

  init(configURL: URL) { self.configURL = configURL }

  /// The Applications page's rows, worked out once per scan rather than on every redraw.
  private(set) var appEntries: [CatalogEntry] = []

  func loadApps() {
    Task {
      apps = await Task.detached(priority: .userInitiated) { AppIndex.scan() }.value
      appEntries = Search.catalog(apps: apps, quicklinks: []).first?.entries ?? []
    }
  }

  func load() {
    do {
      config = try Config.load(from: configURL)
      saved = config
      loadError = nil
    } catch {
      loadError = "\(configURL.path) couldn't be read, so changes here aren't saved. \(error)"
    }
  }

  func saveIfChanged() {
    guard loadError == nil, config != saved else { return }
    do {
      try config.save(to: configURL)
      saved = config
      onSave()
    } catch {
      loadError = "Couldn't save \(configURL.path): \(error.localizedDescription)"
    }
  }

  // MARK: Hotkey recording

  /// The one row whose alias is being typed; starting a recording ends it, and the reverse.
  var editingAlias: HotkeyTarget?

  func startRecording(for target: HotkeyTarget) {
    stopRecording()
    editingAlias = nil
    recordingTarget = target
    recorderMessage = nil
    onRecordingChange(true)
    recordTaps = DoubleTapDetector()
    keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) {
      [weak self] event in
      self?.record(event)
      return event.type == .flagsChanged ? event : nil
    }
  }

  func stopRecording() {
    guard let keyMonitor else { return }
    NSEvent.removeMonitor(keyMonitor)
    self.keyMonitor = nil
    recordingTarget = nil
    onRecordingChange(false)
  }

  private func record(_ event: NSEvent) {
    guard let target = recordingTarget else { return }
    let problem: String?
    if event.type == .flagsChanged {
      // Either side: this page has no keys to click over to the other, as the panel's card has.
      guard let tapped = doubleTap(in: event), let hotkey = Hotkey(doubleTap: tapped.modifiers)
      else { return }
      problem = setHotkey(hotkey, for: target)
    } else {
      recordTaps.keyPressed()
      if event.keyCode == UInt16(kVK_Escape) { return stopRecording() }
      problem = setHotkey(from: event, for: target)
    }
    if let problem {
      recorderMessage = (target, problem)
      return
    }
    stopRecording()
  }

  /// Saves the keys `event` pressed as `target`'s hotkey; why it can't be one otherwise. The
  /// panel's Set Hotkey… records through this too.
  func setHotkey(from event: NSEvent, for target: HotkeyTarget) -> String? {
    guard
      let hotkey = Hotkey(
        keyCode: UInt32(event.keyCode),
        modifiers: GlobalHotKey.carbonModifiers(event.modifierFlags))
    else {
      return
        "Use ⌘, ⌥ or ⌃ (⇧ optional) with a letter, a digit, a symbol, an arrow, Return or Space; ⇧Space; or press one modifier twice."
    }
    return setHotkey(hotkey, for: target)
  }

  /// The double tap a recorder's modifier change completes, as R⇧R⇧.
  func doubleTap(in event: NSEvent) -> Hotkey? {
    GlobalHotKey.doubleTap(in: event, &recordTaps)
  }

  /// Saves `hotkey` as `target`'s; why it can't be otherwise.
  func setHotkey(_ hotkey: Hotkey, for target: HotkeyTarget) -> String? {
    if let owner = config.owner(of: hotkey, except: target) {
      return "Already used by \(name(of: owner))."
    }
    setHotkey(hotkey.spec, for: target)
    // Saved before re-registering, so the new hotkey is the one that comes back.
    saveIfChanged()
    return nil
  }

  // MARK: Per-item settings

  func name(of target: HotkeyTarget) -> String {
    switch target {
    case .launcher: "the Ripcord hotkey"
    case .item(let key):
      commandName(key)
        ?? apps.first { $0.settingsKey == key }?.names[0]
        // Before the Applications page has scanned the apps, ask Launch Services.
        ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: key).map {
          FileManager.default.displayName(atPath: $0.path)
        } ?? key
    case .quicklink(let index):
      config.quicklinks.indices.contains(index) ? config.quicklinks[index].name : "a Quicklink"
    }
  }

  /// A built-in command's title by its settings key. Apart from `name(of:)`, whose one chain of
  /// `??` grew too long for the compiler to type-check in time.
  private func commandName(_ key: String) -> String? {
    if let title = BuiltinCommand.allCases.first(where: { $0.settingsKey == key })?.title {
      return title
    }
    if let title = SystemAction.allCases.first(where: { $0.settingsKey == key })?.title {
      return title
    }
    if let command = extensions.lazy.flatMap(\.commands).first(where: { $0.settingsKey == key }) {
      return command.command.title
    }
    return WindowLayout.allCases.first { $0.settingsKey == key }?.title
  }

  /// The alias; a Quicklink's is its keyword.
  func alias(of target: HotkeyTarget) -> String {
    switch target {
    case .launcher: ""
    case .item(let key): config.item(key).alias ?? ""
    case .quicklink(let index):
      config.quicklinks.indices.contains(index) ? config.quicklinks[index].keyword ?? "" : ""
    }
  }

  func setAlias(_ alias: String, for target: HotkeyTarget) {
    switch target {
    case .launcher: break
    case .item(let key):
      var settings = config.item(key)
      settings.alias = alias
      config.setItem(key, settings)
    case .quicklink(let index):
      guard config.quicklinks.indices.contains(index) else { return }
      config.quicklinks[index].keyword =
        alias.trimmingCharacters(in: .whitespaces).isEmpty ? nil : alias
    }
  }

  func hotkey(of target: HotkeyTarget) -> String? {
    switch target {
    case .launcher: config.hotkey
    case .item(let key): config.item(key).hotkey
    case .quicklink(let index):
      config.quicklinks.indices.contains(index) ? config.quicklinks[index].hotkey : nil
    }
  }

  func setHotkey(_ spec: String?, for target: HotkeyTarget) {
    switch target {
    case .launcher:
      if let spec { config.hotkey = spec }
    case .item(let key):
      var settings = config.item(key)
      settings.hotkey = spec
      config.setItem(key, settings)
    case .quicklink(let index):
      guard config.quicklinks.indices.contains(index) else { return }
      config.quicklinks[index].hotkey = spec
    }
  }

  func isEnabled(_ target: HotkeyTarget) -> Bool {
    switch target {
    case .launcher: true
    case .item(let key): config.item(key).isEnabled
    case .quicklink(let index):
      config.quicklinks.indices.contains(index) ? config.quicklinks[index].isEnabled : true
    }
  }

  func setEnabled(_ enabled: Bool, for target: HotkeyTarget) {
    switch target {
    case .launcher: break
    case .item(let key):
      var settings = config.item(key)
      settings.isEnabled = enabled
      config.setItem(key, settings)
    case .quicklink(let index):
      guard config.quicklinks.indices.contains(index) else { return }
      config.quicklinks[index].isEnabled = enabled
    }
  }
}

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
  let model: SettingsModel
  private lazy var window: NSWindow = {
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 860, height: 640),
      styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
      backing: .buffered, defer: false)
    window.title = "Ripcord Settings"
    window.titlebarAppearsTransparent = true
    // The page says where you are; the title bar keeps only the traffic lights.
    window.titleVisibility = .hidden
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(rootView: SettingsView(model: model))
    window.delegate = self
    window.center()
    return window
  }()

  private var welcomeWindow: NSWindow?
  /// Tracked rather than read from `window`, which is lazy and would be built just to ask.
  private var isSettingsOpen = false
  private static let onboardingShownKey = "extensionsOnboardingShown"

  /// What the onboarding's Extensions page fetches and installs, set by the app.
  var onboarding = OnboardingActions(offered: { .success([]) }, install: { _ in [] })

  /// The onboarding, once, to whoever hasn't seen the one that offers the Store's extensions: at
  /// a first launch, and to a user from before it; closing it counts as seen. `-showOnboarding
  /// YES` on the command line shows it again, to work on it.
  func showWelcomeIfNew() {
    let asked = UserDefaults.standard.bool(forKey: "showOnboarding")
    guard asked || !UserDefaults.standard.bool(forKey: Self.onboardingShownKey) else { return }
    model.load()
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 640, height: 640),
      styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
    window.titlebarAppearsTransparent = true
    window.titleVisibility = .hidden
    window.isReleasedWhenClosed = false
    let content = NSHostingView(
      rootView: OnboardingView(model: model, actions: onboarding) { [weak window] in
        window?.performClose(nil)
      })
    window.contentView = content
    window.setContentSize(OnboardingView.size)
    window.delegate = self
    window.center()
    welcomeWindow = window
    NSApp.setActivationPolicy(.regular)
    bringForward(window)
  }

  /// Closes the window on Esc and steps through the pages on ↑ and ↓ while it's open, as
  /// Raycast's settings do. An AppKit monitor, since SwiftUI's key handlers missed held keys.
  private var escMonitor: Any?

  init(model: SettingsModel) { self.model = model }

  /// Becomes a regular app while the window is open, as Raycast does: macOS 14 only lets an
  /// accessory app ask to come forward, and the request loses to the app the user was in.
  /// `configuring` turns to the page of the command or app with that settings key.
  func show(configuring key: String? = nil) {
    model.rescanExtensions()
    if let key { model.requestedKey = key }
    // On the screen the panel was on, the pointer's: `center()` alone uses the screen macOS
    // counts as main, which can be another display, and a closed window keeps its old place.
    if !window.isVisible,
      let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
    {
      let area = screen.visibleFrame
      let size = window.frame.size
      window.setFrameOrigin(
        NSPoint(
          x: (area.midX - size.width / 2).rounded(), y: (area.midY - size.height / 2).rounded()))
    }
    isSettingsOpen = true
    model.sidebarFocusRequest += 1
    NSApp.setActivationPolicy(.regular)
    if escMonitor == nil {
      escMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
        guard let self else { return event }
        if let step = pageStep(event) {
          NotificationCenter.default.post(
            name: step > 0 ? Self.nextPage : Self.previousPage, object: nil)
          return nil
        }
        guard event.keyCode == UInt16(kVK_Escape), event.window === window,
          // Esc stops a recording, and cancels Japanese input that's still being composed.
          model.recordingTarget == nil,
          // Esc in an alias being typed ends the edit instead.
          model.editingAlias == nil,
          (window.firstResponder as? NSTextView)?.hasMarkedText() != true
        else { return event }
        // A search typed in the sidebar is cleared first, as in Raycast.
        if !model.sidebarQuery.isEmpty {
          model.sidebarQuery = ""
          return nil
        }
        window.performClose(nil)
        // Esc cancels, as in the panel: the next open starts over on General, at the top. Other
        // ways of closing keep the page.
        window.contentView = NSHostingView(rootView: SettingsView(model: model))
        return nil
      }
    }
    bringForward(window)
  }

  /// Bumped by each `bringForward`, so only the latest one keeps asking.
  private var activationRequest = 0

  /// Brings `target` in front and asks to become the active app, at once, inside the key press
  /// or click that opened it, which macOS grants most readily, then again for up to a second:
  /// the policy change lands a run loop pass later, and a request lost to the app the user was
  /// in leaves the window grayed out behind that app's, with the keys going to it.
  private func bringForward(_ target: NSWindow) {
    activationRequest += 1
    let request = activationRequest
    let previous = NSWorkspace.shared.frontmostApplication
    func attempt(_ number: Int) {
      NSApp.activate()
      // On top of other apps' windows even if macOS turns the request down.
      target.orderFrontRegardless()
      target.makeKey()
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [self] in
        let front = NSWorkspace.shared.frontmostApplication
        guard request == activationRequest, target.isVisible,
          !NSApp.isActive || !target.isKeyWindow,
          // The user has moved on: to another app, the panel, or a dialog of their own.
          front == previous || front == .current,
          NSApp.keyWindow == nil || NSApp.keyWindow === target,
          NSApp.modalWindow == nil, target.attachedSheet == nil
        else { return }
        guard number < 10 else {
          // Read with: log show --predicate 'subsystem == "io.github.meltin.ripcord"'
          Self.log.error(
            "Window stayed in the background: active \(NSApp.isActive, privacy: .public), key \(target.isKeyWindow, privacy: .public), frontmost \(front?.bundleIdentifier ?? "-", privacy: .public)"
          )
          return
        }
        attempt(number + 1)
      }
    }
    attempt(1)
  }

  private static let log = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "io.github.meltin.ripcord", category: "settings")

  /// Posted for the sidebar to move to the next or previous page.
  static let nextPage = Notification.Name("RipcordSettingsNextPage")
  static let previousPage = Notification.Name("RipcordSettingsPreviousPage")

  /// +1 for ↓ and -1 for ↑, held down too, unless a field, an alias or a hotkey recording has
  /// the keys.
  private func pageStep(_ event: NSEvent) -> Int? {
    guard event.window === window,
      event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty,
      model.recordingTarget == nil, model.editingAlias == nil,
      !(window.firstResponder is NSText)
    else { return nil }
    switch Int(event.keyCode) {
    case kVK_DownArrow: return 1
    case kVK_UpArrow: return -1
    default: return nil
    }
  }

  func windowWillClose(_ notification: Notification) {
    model.stopRecording()
    if (notification.object as? NSWindow) === welcomeWindow {
      UserDefaults.standard.set(true, forKey: Self.onboardingShownKey)
      welcomeWindow = nil
    } else {
      isSettingsOpen = false
      // Opened again, it lists the pages rather than an old search.
      model.sidebarQuery = ""
      if let escMonitor { NSEvent.removeMonitor(escMonitor) }
      escMonitor = nil
    }
    // An accessory again once neither window is open.
    if !isSettingsOpen, welcomeWindow == nil {
      NSApp.setActivationPolicy(.accessory)
      // Switchers such as AltTab note the policy only as apps activate and deactivate; without
      // this, Ripcord stays listed with no windows after Settings closes.
      NSApp.deactivate()
    }
  }

  /// Picks up edits made to the file in an editor while the window was in the background.
  func windowDidBecomeKey(_ notification: Notification) {
    model.load()
  }

  /// Switching away mid-recording must not leave Ripcord's hotkeys unregistered.
  func windowDidResignKey(_ notification: Notification) {
    model.stopRecording()
  }
}

private enum SettingsPage: String, CaseIterable, Identifiable {
  case general = "General"
  case permissions = "Permissions"
  case about = "About"
  case applications = "Applications"
  case fileSearch = "File Search"
  case quicklinks = "Quicklinks"
  case clipboardHistory = "Clipboard History"
  case snippets = "Snippets"
  case systemActions = "System Actions"
  case windowManagement = "Window Management"
  case notes = "Notes"
  case scripts = "Script Commands"
  case emoji = "Emoji & Symbols"
  case ripcord = "Ripcord"

  var id: Self { self }

  /// The icon review's picture for the page, as its commands show; nil draws its symbol.
  var art: IconTile.Art? {
    switch self {
    case .applications: .picture("applications")
    case .windowManagement: .layout(.leftHalf)
    case .clipboardHistory: BuiltinCommand.clipboardHistory.art
    case .snippets: BuiltinCommand.searchSnippets.art
    case .notes: BuiltinCommand.ripcordNotes.art
    case .ripcord: BuiltinCommand.settings.art
    default: nil
    }
  }

  var symbol: String {
    switch self {
    case .general: "slider.horizontal.3"
    case .permissions: "lock.shield.fill"
    case .about: "info.circle"
    case .applications: "square.grid.2x2.fill"
    case .fileSearch: "doc.text.magnifyingglass"
    case .quicklinks: "link"
    case .clipboardHistory: "list.clipboard.fill"
    case .snippets: "doc.plaintext.fill"
    case .systemActions: "gearshape.fill"
    case .windowManagement: "rectangle.split.2x1.fill"
    case .notes: "note.text"
    case .emoji: "face.smiling"
    case .scripts: "terminal"
    case .ripcord: "command"
    }
  }

  var color: Color {
    switch self {
    case .general, .about, .systemActions, .ripcord, .fileSearch: .gray
    case .permissions: .green
    case .applications, .snippets: .blue
    case .quicklinks: .purple
    case .clipboardHistory: .red
    case .windowManagement: .indigo
    case .notes: .orange
    case .emoji: .orange
    case .scripts: .gray
    }
  }

  /// What the page's header says it's for.
  var summary: String {
    switch self {
    case .general, .about: ""
    case .permissions:
      "What Ripcord may do on your Mac, and which features need it. Each is asked for on first use too."
    case .applications:
      "An alias to type in the panel, a hotkey to open it from anywhere; unchecked apps never show in search."
    case .fileSearch:
      "Find files in your home folder by name, through Spotlight. Its alias takes a name after a space, as “f report”. In the panel, Space on an empty search switches to it, and “in” then Space searches the text inside files; ⌫ goes back."
    case .quicklinks:
      "Type a keyword, a space and a query in the panel. {query} in the URL is replaced by what you type."
    case .clipboardHistory:
      "Text, images and files you copy, searchable and ready to paste. Switching it off also stops recording."
    case .snippets: "Text you save and paste with Search Snippets."
    case .systemActions:
      "Lock, sleep, control music and volume, and manage apps, the Trash and disks."
    case .windowManagement:
      "Put the frontmost window in a half, quarter or third, or on another display."
    case .scripts:
      "Raycast Script Commands in the folders below. Give one an alias or hotkey from its ⌘K in the panel."
    case .emoji:
      "Search emoji and symbols by their English or Japanese names, and paste or copy one."
    case .notes:
      "Notes in a floating window, each kept as a Markdown file in ~/.config/ripcord/notes."
    case .ripcord: "Ripcord's own commands."
    }
  }

  /// The commands a page lists, by settings key; nil for pages built another way.
  var commandKeys: Set<String>? {
    switch self {
    case .clipboardHistory, .snippets, .notes, .emoji, .ripcord, .quicklinks, .scripts,
      .fileSearch:
      Set(BuiltinCommand.allCases.filter { $0.settingsPage == self }.map(\.settingsKey))
    case .systemActions:
      Set(SystemAction.allCases.map(\.settingsKey)).union(
        BuiltinCommand.allCases.filter { $0.settingsPage == self }.map(\.settingsKey))
    case .windowManagement: Set(WindowLayout.allCases.map(\.settingsKey))
    case .general, .permissions, .about, .applications: nil
    }
  }
}

/// Each setting's row text, which the sidebar's search looks through too.
private enum SettingText {
  static let scriptFolders = SettingsSearch.Item(
    title: "Folders",
    detail: "Scripts with @raycast metadata in these folders, not their subfolders.")
  static let launchAtLogin = SettingsSearch.Item(
    title: "Launch at Login", detail: "Start Ripcord when you log in, so the hotkey always works.")
  static let checkForUpdates = SettingsSearch.Item(
    title: "Check for Updates Automatically",
    detail: "Looks for a new version once a day, and offers to install it.")
  static let checkForUpdatesNow = SettingsSearch.Item(
    title: "Ripcord Updates", detail: "Checks for a new version now.")
  static let hotkey = SettingsSearch.Item(
    title: "Ripcord Hotkey",
    detail: "Shows the panel from any app. Click, then press the new keys; Esc cancels.")
  static let inputSource = SettingsSearch.Item(
    title: "Auto-switch Input Source",
    detail: "Switches to this input source while the panel is open, and back when it closes.")
  static let pinnedRows = SettingsSearch.Item(
    title: "Active Rows",
    detail:
      "Where Active, the rows of what extensions run in the background, shows in the root search.")
  static let configFile = SettingsSearch.Item(
    title: "Config File",
    detail: "Every change here is saved to this file, and edits to the file show up here.")
  static let snippetExpansion = SettingsSearch.Item(
    title: "Enable Snippet Expansion",
    detail: "Typing a snippet's keyword in any app replaces it with the snippet.")
  static let expansionMode = SettingsSearch.Item(
    title: "Expansion Mode",
    detail: "Expand as the keyword is typed, or once a space or punctuation follows it.")
  static let expandWithinWords = SettingsSearch.Item(
    title: "Expand within Words",
    detail: "Off, a keyword expands only as a word of its own, not at the end of a longer one.")
  static let overrideSystemSnippets = SettingsSearch.Item(
    title: "Override System Snippets",
    detail:
      "Expand keywords that are also macOS text replacements. Off, they're left to macOS, so the two don't both insert."
  )
  static let injectionDelay = SettingsSearch.Item(
    title: "Injection Delay",
    detail:
      "In Immediately mode, wait before expanding, so a word that contains a keyword can be typed, and slow apps keep up."
  )
  static let responseTime = SettingsSearch.Item(
    title: "Response Time",
    detail:
      "How long the clipboard holds the expansion; the slowest also wait before pasting. Slower suits apps that drop characters."
  )
  static let completionSound = SettingsSearch.Item(
    title: "Completion Sound", detail: "Play a sound when a keyword expands.")
  static let disabledApps = SettingsSearch.Item(
    title: "Disabled Applications", detail: "Apps where keywords are never expanded.")
  /// General's group for how the panel looks, as Raycast's Appearance.
  static let appearance = SettingsSearch.Item(
    title: "Appearance", detail: "How the panel looks: the shader behind it.")
  static let backdrop = SettingsSearch.Item(
    title: "Backdrop",
    detail:
      "A Metal shader animated behind the panel's text. Open Folder shows where your own .metal files go."
  )
  static let keepHistoryFor = SettingsSearch.Item(
    title: "Keep History For",
    detail:
      "How long an entry stays after it was last copied; pinned ones stay always. Shortened, older entries go at once."
  )
  static let maxEntries = SettingsSearch.Item(
    title: "Maximum Entries",
    detail:
      "The most entries kept, newest first, besides pinned ones. Lowered, the oldest go at once."
  )
  static let clearHistory = SettingsSearch.Item(
    title: "Clear History", detail: "Delete every entry but the pinned ones.")
  static let textRecognition = SettingsSearch.Item(
    title: "Text Recognition",
    detail: "Text content in images will be automatically extracted and can be searched.")
  static let recognitionMode = SettingsSearch.Item(
    title: "Recognition Mode",
    detail:
      "Choose between faster processing or more accurate text recognition. Accurate mode uses more CPU resources."
  )
  static let clipboardDisabledApps = SettingsSearch.Item(
    title: "Disabled Applications",
    detail: "Clipboard changes from these applications will not be recorded.")
  static let clipboardPrimaryAction = SettingsSearch.Item(
    title: "Primary Action", detail: "What Return does on an entry; the other is on ⌘↵.")
  static let preferPlainText = SettingsSearch.Item(
    title: "Prefer Pasting as Plain Text",
    detail:
      "When enabled, pasting will prioritise plain text over restoring the original formats.")
  static let showLinkPreviews = SettingsSearch.Item(
    title: "Show Visual Information for Links",
    detail:
      "When enabled, social card images and favicons are fetched and displayed for links, here, for Quicklinks and for extensions' rows that ask."
  )
  static let updateAfterAction = SettingsSearch.Item(
    title: "Update History After Action",
    detail:
      "When enabled, clipboard items are moved to the top of the history after a copy or paste action."
  )
  static let emojiColumns = SettingsSearch.Item(
    title: "Column Count", detail: "How many emoji each row of the grid has.")
  static let emojiPrimaryAction = SettingsSearch.Item(
    title: "Primary Action", detail: "What Return does on an emoji; the other is on ⌘↵.")
  static let emojiSkinTone = SettingsSearch.Item(
    title: "Emoji Skin Tone",
    detail: "The skin tone of the emoji that have them, as ⌘K sets it too.")
  static let disableInlineEmoji = SettingsSearch.Item(
    title: "Disable Inline Emoji Picker",
    detail:
      "When enabled, typing : in Ripcord's text fields no longer opens the inline emoji picker.")
  static let escapeLosesFocus = SettingsSearch.Item(
    title: "Escape Key Loses Focus",
    detail:
      "When enabled, pressing Escape in Notes makes the window lose focus instead of closing it.")
  static let moveCheckedTasks = SettingsSearch.Item(
    title: "Move Checked Tasks to Bottom",
    detail: "When you check off a task, move it below the unchecked tasks in its list.")
  static let notesZoom = SettingsSearch.Item(
    title: "Zoom", detail: "Adjust the zoom level in the Notes content.")
  static let passSelectedText = SettingsSearch.Item(
    title: "Pass Selected Text as Argument",
    detail:
      "When enabled, a Quicklink's hotkey fills its {query} with the text selected in the app in front."
  )
  static let snippetDeleteWarning = SettingsSearch.Item(
    title: "Show Warning Before Deleting Snippets",
    detail: "Ask for confirmation before a snippet is deleted.")
  static let quicklinkDeleteWarning = SettingsSearch.Item(
    title: "Show Warning Before Deleting Quicklinks",
    detail: "Ask for confirmation before a Quicklink is deleted.")
  static let warnBeforeEmptyingTrash = SettingsSearch.Item(
    title: "Show Warning Before Emptying Trash",
    detail: "Ask before emptying; it can't be undone.")
  static let warnBeforeQuittingAll = SettingsSearch.Item(
    title: "Show Warning Before Quitting Applications",
    detail: "Ask before every open app is told to quit.")
  static let quitAllExcluded = SettingsSearch.Item(
    title: "Excluded Applications",
    detail: "These applications will remain open when quitting all applications.")
  static let warnBeforeQuittingOthers = SettingsSearch.Item(
    title: "Show Warning Before Quitting Applications",
    detail: "Ask before every app but the frontmost one is told to quit.")
  static let quitOthersExcluded = SettingsSearch.Item(
    title: "Excluded Applications",
    detail: "These applications will remain open when quitting all but the frontmost one.")
  static let windowGap = SettingsSearch.Item(
    title: "Window Gap", detail: "Gap between windows")
  static let screenGap = SettingsSearch.Item(
    title: "Screen Gap", detail: "Gap from windows to the screen edge")
  static let cycling = SettingsSearch.Item(
    title: "Cycling",
    detail:
      "Using a half again on the same window goes ½ → ⅔ → ⅓ and back to ½, as Raycast's Cycle ½, ⅔, and ⅓."
  )
}

extension SettingsPage {
  /// What the sidebar's search finds the page by. About's update rows are left out where
  /// they are, in a copy Nix updates.
  func searchPage(updates: Bool) -> SettingsSearch.Page {
    let settings: [SettingsSearch.Item] =
      switch self {
      case .general:
        [
          SettingText.launchAtLogin, SettingText.hotkey, SettingText.inputSource,
          SettingText.pinnedRows, SettingText.appearance, SettingText.backdrop,
          SettingText.configFile,
        ]
      case .quicklinks: [SettingText.passSelectedText, SettingText.quicklinkDeleteWarning]
      case .systemActions:
        [
          SettingText.warnBeforeEmptyingTrash, SettingText.warnBeforeQuittingAll,
          SettingText.quitAllExcluded, SettingText.warnBeforeQuittingOthers,
          SettingText.quitOthersExcluded,
        ]
      case .notes:
        [SettingText.escapeLosesFocus, SettingText.moveCheckedTasks, SettingText.notesZoom]
      case .scripts: [SettingText.scriptFolders]
      case .windowManagement: [SettingText.windowGap, SettingText.screenGap, SettingText.cycling]
      case .emoji:
        [
          SettingText.emojiColumns, SettingText.emojiPrimaryAction, SettingText.emojiSkinTone,
          SettingText.disableInlineEmoji,
        ]
      case .clipboardHistory:
        [
          SettingText.keepHistoryFor, SettingText.maxEntries, SettingText.clearHistory,
          SettingText.textRecognition, SettingText.recognitionMode,
          SettingText.clipboardDisabledApps, SettingText.clipboardPrimaryAction,
          SettingText.preferPlainText, SettingText.showLinkPreviews, SettingText.updateAfterAction,
        ]
      case .snippets:
        [
          SettingText.snippetExpansion, SettingText.expansionMode, SettingText.expandWithinWords,
          SettingText.overrideSystemSnippets, SettingText.injectionDelay, SettingText.responseTime,
          SettingText.completionSound, SettingText.disabledApps, SettingText.snippetDeleteWarning,
        ]
      case .about: updates ? [SettingText.checkForUpdatesNow, SettingText.checkForUpdates] : []
      // Its rows are the permissions, read from where they're drawn.
      case .permissions: Permission.allCases.map { .init(title: $0.title, detail: $0.purpose) }
      default: []
      }
    let keys = commandKeys ?? []
    // The commands its Commands card lists.
    let commands = Search.catalog(apps: [], quicklinks: []).flatMap(\.entries).filter {
      if case .item(let key) = $0.target { keys.contains(key) } else { false }
    }
    return SettingsSearch.Page(
      name: rawValue, settings: settings, commands: commands.map { .init(title: $0.title) })
  }
}

extension BuiltinCommand {
  /// The settings page that lists it; exhaustive, so a new command can't go missing there.
  fileprivate var settingsPage: SettingsPage {
    switch self {
    case .clipboardHistory: .clipboardHistory
    case .searchSnippets, .createSnippet, .exportSnippets, .importSnippets: .snippets
    case .createQuicklink, .searchQuicklinks, .importQuicklinks, .exportQuicklinks: .quicklinks
    case .ripcordNotes, .createNote, .searchNotes: .notes
    case .runningApplications: .systemActions
    case .searchFiles: .fileSearch
    case .searchEmoji: .emoji
    case .searchScriptCommands: .scripts
    case .settings, .store, .resetWindowPosition, .checkForUpdates, .quit: .ripcord
    }
  }
}

struct SettingsView: View {
  @Bindable var model: SettingsModel
  @State private var selection = SettingsSelection.page(.general)

  var body: some View {
    // Laid out by hand rather than with NavigationSplitView, which shrank the sidebar to fit
    // and cut its labels short.
    HStack(spacing: 0) {
      Sidebar(selection: $selection, model: model)
        .frame(width: 220)
      Divider()
      Group {
        switch selection {
        case .extension(let id):
          if let installed = model.extensions.first(where: { $0.id == id }) {
            ExtensionPage(installed: installed, model: model) {
              selection = .page(.general)
            }
          }
        case .page(let page):
          switch page {
          case .general: PageScroll(model: model) { GeneralPage(model: model) }
          case .permissions:
            PageScroll(model: model) {
              PageHeader(page: .permissions)
              PermissionsCard()
            }
          case .about: PageScroll(model: model) { AboutPage(model: model) }
          case .applications: ApplicationsPage(model: model)
          case .quicklinks:
            PageScroll(model: model) {
              PageHeader(page: .quicklinks)
              Card {
                SettingRow(
                  title: SettingText.passSelectedText.title,
                  description: SettingText.passSelectedText.detail
                ) {
                  Toggle(
                    SettingText.passSelectedText.title,
                    isOn: $model.config.quicklinkSettings.passSelectedText
                  )
                  .labelsHidden()
                  .toggleStyle(.switch)
                }
                Divider()
                SettingRow(
                  title: SettingText.quicklinkDeleteWarning.title,
                  description: SettingText.quicklinkDeleteWarning.detail
                ) {
                  Toggle(
                    SettingText.quicklinkDeleteWarning.title,
                    isOn: $model.config.quicklinkSettings.showDeleteWarning
                  )
                  .labelsHidden()
                  .toggleStyle(.switch)
                }
              }
              QuicklinksPage(model: model)
              CommandsList(model: model, page: .quicklinks)
            }
          case .systemActions:
            PageScroll(model: model) {
              PageHeader(page: .systemActions)
              SystemActionSettingsCards(settings: $model.config.systemActions)
              CommandsList(model: model, page: .systemActions)
            }
          case .notes:
            PageScroll(model: model) {
              PageHeader(page: .notes)
              Card {
                SettingRow(
                  title: SettingText.escapeLosesFocus.title,
                  description: SettingText.escapeLosesFocus.detail
                ) {
                  Toggle(
                    SettingText.escapeLosesFocus.title, isOn: $model.config.notes.escapeLosesFocus
                  )
                  .labelsHidden()
                  .toggleStyle(.switch)
                }
                Divider()
                SettingRow(
                  title: SettingText.moveCheckedTasks.title,
                  description: SettingText.moveCheckedTasks.detail
                ) {
                  Toggle(
                    SettingText.moveCheckedTasks.title,
                    isOn: $model.config.notes.moveCheckedTasksToBottom
                  )
                  .labelsHidden()
                  .toggleStyle(.switch)
                }
                Divider()
                NotesZoomRow()
              }
              CommandsList(model: model, page: .notes)
            }
          case .snippets:
            PageScroll(model: model) {
              PageHeader(page: .snippets)
              SnippetExpansionSettings(expansion: $model.config.snippetExpansion)
              CommandsList(model: model, page: .snippets)
            }
          case .clipboardHistory:
            PageScroll(model: model) {
              PageHeader(page: .clipboardHistory)
              ClipboardHistorySettings(model: model)
              CommandsList(model: model, page: .clipboardHistory)
            }
          case .scripts:
            PageScroll(model: model) {
              PageHeader(page: .scripts)
              Card {
                SettingRow(
                  title: SettingText.scriptFolders.title,
                  description: SettingText.scriptFolders.detail
                ) { EmptyView() }
                FolderList(folders: $model.config.scriptFolders)
              }
              CommandsList(model: model, page: .scripts)
            }
          case .emoji:
            PageScroll(model: model) {
              PageHeader(page: .emoji)
              EmojiSettingsCard(model: model)
              CommandsList(model: model, page: .emoji)
            }
          case .windowManagement:
            PageScroll(model: model) {
              PageHeader(page: .windowManagement)
              Card {
                GapRow(item: SettingText.windowGap, gap: $model.config.windowGap)
                Divider()
                GapRow(item: SettingText.screenGap, gap: $model.config.screenGap)
                Divider()
                SettingRow(
                  title: SettingText.cycling.title, description: SettingText.cycling.detail
                ) {
                  Toggle(SettingText.cycling.title, isOn: $model.config.cycleHalves)
                    .labelsHidden()
                    .toggleStyle(.switch)
                }
              }
              CommandsList(model: model, page: .windowManagement)
            }
          default:
            PageScroll(model: model) {
              PageHeader(page: page)
              CommandsList(model: model, page: page)
            }
          }
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(Color(nsColor: .windowBackgroundColor))
    }
    .ignoresSafeArea()
    .frame(minWidth: 760, minHeight: 520)
    .onChange(of: model.config) { model.saveIfChanged() }
    .onChange(of: model.requestedKey, initial: true) {
      guard let key = model.requestedKey else { return }
      // The page turned to shows in the sidebar's list, not under a search left in it.
      model.sidebarQuery = ""
      // An extension's command turns to its extension's page; a key no page lists as a command
      // is an app's, or a Quicklink's.
      if let installed = model.extensions.first(where: { installed in
        installed.settingsKey == key || installed.commands.contains { $0.settingsKey == key }
      }) {
        selection = .extension(installed.id)
      } else {
        selection = .page(
          key.hasPrefix("quicklink:")
            ? .quicklinks
            : SettingsPage.allCases.first { $0.commandKeys?.contains(key) == true }
              ?? .applications)
      }
      model.requestedKey = nil
    }
    // A recording left running on a page no longer shown would swallow every key typed.
    .onChange(of: selection) {
      model.stopRecording()
      model.editingAlias = nil
    }
  }
}

/// What the sidebar has selected: one of Ripcord's own pages, or an installed extension's, by
/// its id.
private enum SettingsSelection: Hashable {
  case page(SettingsPage)
  case `extension`(String)
}

/// The pages, on the translucent sidebar material: General, then a gap, then the built-in
/// features, then the installed extensions under their heading, as Raycast lists store ones.
/// ↑ and ↓ step through them, as in Raycast's settings. "Search settings..." stays at the top;
/// typing lists the pages found, with their settings and commands that match, and ↑ ↓ and
/// Return pick one, as Raycast's does.
private struct Sidebar: View {
  @Binding var selection: SettingsSelection
  @Bindable var model: SettingsModel
  /// The highlighted result, by its place among `rows`.
  @State private var highlighted = 0

  /// A result row: its page, and the setting or command it names, if it isn't the page's own.
  private struct Row: Hashable {
    let target: SettingsSelection
    let title: String?
  }

  /// Every page in the sidebar's order, built-in then extensions.
  private var targets: [SettingsSelection] {
    SettingsPage.allCases.map { .page($0) } + model.extensions.map { .extension($0.id) }
  }

  private var results: [(target: SettingsSelection, found: SettingsSearch.Page)]? {
    let updates = model.updater?.isAvailable == true
    let query = model.sidebarQuery
    guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
    // One page at a time, so a built-in and an extension of the same name stay apart.
    return targets.compactMap { target in
      SettingsSearch.results(query, in: [searchPage(target, updates: updates)])?.first.map {
        (target, $0)
      }
    }
  }

  private func searchPage(_ target: SettingsSelection, updates: Bool) -> SettingsSearch.Page {
    switch target {
    case .page(let page): return page.searchPage(updates: updates)
    case .extension(let id):
      let installed = model.extensions.first { $0.id == id }
      return SettingsSearch.Page(
        name: installed?.manifest.title ?? id,
        settings: (installed?.manifest.preferences ?? []).map {
          SettingsSearch.Item(title: $0.title ?? $0.name, detail: $0.description ?? "")
        },
        commands: (installed?.commands ?? []).map { SettingsSearch.Item(title: $0.command.title) })
    }
  }

  private var rows: [Row] {
    (results ?? []).flatMap { result in
      [Row(target: result.target, title: nil)]
        + (result.found.settings + result.found.commands).map {
          Row(target: result.target, title: $0.title)
        }
    }
  }

  var body: some View {
    VStack(spacing: 0) {
      searchField
        // Below the window's traffic lights.
        .padding(.top, 40)
        .padding(.horizontal, 10)
        .padding(.bottom, 8)
      ScrollViewReader { proxy in
        ScrollView {
          VStack(alignment: .leading, spacing: 2) {
            if let results {
              found(results)
            } else {
              row(.page(.general))
              row(.page(.permissions))
              row(.page(.about))
              heading("Built-in")
              ForEach(
                SettingsPage.allCases.filter { ![.general, .permissions, .about].contains($0) }
              ) {
                row(.page($0))
              }
              if !model.extensions.isEmpty {
                heading("Extensions")
                ForEach(model.extensions) { row(.extension($0.id)) }
              }
            }
          }
          .padding(.horizontal, 10)
        }
        // A margin rather than padding, so a page scrolled into view stops short of the edge.
        .contentMargins(.bottom, 12, for: .scrollContent)
        // A short window cuts the list off; ↑ and ↓ keep the page they reach in view.
        .onChange(of: selection) { proxy.scrollTo(selection) }
        .onChange(of: highlighted) { proxy.scrollTo(highlighted) }
      }
    }
    .scrollIndicators(.never)
    .background(SidebarMaterial())
    .onReceive(NotificationCenter.default.publisher(for: SettingsWindowController.nextPage)) { _ in
      step(1)
    }
    .onReceive(NotificationCenter.default.publisher(for: SettingsWindowController.previousPage)) {
      _ in step(-1)
    }
  }

  private var searchField: some View {
    HStack(spacing: 6) {
      Glyph("magnifyingglass", pointSize: 13).foregroundStyle(.secondary)
      SearchField(
        text: model.sidebarQuery, placeholder: "Search settings...", fontSize: 13,
        focusRequest: model.sidebarFocusRequest,
        onChange: {
          model.sidebarQuery = $0
          highlighted = 0
        },
        onCommand: { command in
          switch command {
          case .up: step(-1)
          case .down: step(1)
          case .submit: open(highlighted)
          default: break
          }
        })
      if !model.sidebarQuery.isEmpty {
        Button {
          model.sidebarQuery = ""
        } label: {
          Glyph("xmark.circle.fill", pointSize: 13).foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
      }
    }
    .padding(.horizontal, 12)
    .frame(height: 32)
    // A bordered capsule, as Raycast's settings draw theirs.
    .background(Capsule().fill(Color.primary.opacity(0.05)))
    .overlay(Capsule().strokeBorder(Color.primary.opacity(0.1)))
  }

  /// A group's name over its rows.
  private func heading(_ title: String) -> some View {
    Text(title)
      .font(.system(size: Metrics.settingsSidebarSectionFontSize, weight: .medium))
      .foregroundStyle(.secondary)
      .padding(.horizontal, 8)
      .padding(.top, 14)
      .padding(.bottom, 2)
  }

  /// The pages found, each with "Settings" and "Commands" under it for what matched.
  @ViewBuilder
  private func found(_ results: [(target: SettingsSelection, found: SettingsSearch.Page)])
    -> some View
  {
    if results.isEmpty {
      Text("No Results").font(.system(size: Metrics.settingsSidebarFontSize))
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity).padding(.top, 12)
    }
    let rows = rows
    ForEach(results, id: \.target) { result in
      resultRow(rows, Row(target: result.target, title: nil))
      section("Settings", result.found.settings, of: result.target, rows: rows)
      section("Commands", result.found.commands, of: result.target, rows: rows)
    }
    .padding(.bottom, 4)
  }

  @ViewBuilder
  private func section(
    _ heading: String, _ items: [SettingsSearch.Item], of target: SettingsSelection, rows: [Row]
  ) -> some View {
    if !items.isEmpty {
      Text(heading)
        .font(.system(size: Metrics.settingsSidebarSectionFontSize, weight: .medium))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 18)
        .padding(.top, 2)
      ForEach(items, id: \.title) { resultRow(rows, Row(target: target, title: $0.title)) }
    }
  }

  private func resultRow(_ rows: [Row], _ row: Row) -> some View {
    let index = rows.firstIndex(of: row) ?? 0
    return Button {
      open(index)
    } label: {
      HStack(spacing: 10) {
        SelectionIcon(target: row.target, model: model, size: row.title == nil ? 22 : 18)
        Text(marked(row.title ?? name(of: row.target)))
          .font(.system(size: Metrics.settingsSidebarFontSize)).lineLimit(1)
        Spacer(minLength: 0)
      }
      .padding(.leading, row.title == nil ? 8 : 18)
      .padding(.trailing, 8)
      .frame(height: row.title == nil ? 32 : 28)
      .background(
        RoundedRectangle(cornerRadius: 8)
          .fill(index == highlighted ? Color.primary.opacity(0.09) : .clear)
      )
      .contentShape(RoundedRectangle(cornerRadius: 8))
    }
    .buttonStyle(.plain)
    .id(index)
  }

  private func name(of target: SettingsSelection) -> String {
    switch target {
    case .page(let page): page.rawValue
    case .extension(let id): model.extensions.first { $0.id == id }?.manifest.title ?? id
    }
  }

  /// The query's first run in the title marked, as Raycast marks it.
  private func marked(_ title: String) -> AttributedString {
    var text = AttributedString(title)
    let query = model.sidebarQuery.trimmingCharacters(in: .whitespaces)
    if !query.isEmpty,
      let range = text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive])
    {
      text[range].backgroundColor = Color.accentColor.opacity(0.3)
    }
    return text
  }

  private func open(_ index: Int) {
    let rows = rows
    guard rows.indices.contains(index) else { return }
    highlighted = index
    selection = rows[index].target
  }

  /// Through the results while searching, through the pages otherwise.
  private func step(_ offset: Int) {
    if results != nil {
      highlighted = min(max(highlighted + offset, 0), max(rows.count - 1, 0))
      return
    }
    let targets = targets
    guard let index = targets.firstIndex(of: selection) else { return }
    selection = targets[min(max(index + offset, 0), targets.count - 1)]
  }

  private func row(_ item: SettingsSelection) -> some View {
    Button {
      selection = item
      // Out of a field on the page, so the arrows step through pages again.
      NSApp.keyWindow?.makeFirstResponder(nil)
    } label: {
      HStack(spacing: 10) {
        SelectionIcon(target: item, model: model, size: 22)
        Text(name(of: item)).font(.system(size: Metrics.settingsSidebarFontSize)).lineLimit(1)
        Spacer(minLength: 0)
      }
      .padding(.horizontal, 8)
      .frame(height: 32)
      .background(
        RoundedRectangle(cornerRadius: 8)
          .fill(item == selection ? Color.primary.opacity(0.09) : .clear)
      )
      .contentShape(RoundedRectangle(cornerRadius: 8))
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(item == selection ? .isSelected : [])
    .id(item)
  }
}

/// A page's icon in the sidebar: a built-in's, or an extension's own.
private struct SelectionIcon: View {
  let target: SettingsSelection
  let model: SettingsModel
  let size: CGFloat

  var body: some View {
    switch target {
    case .page(let page): PageIcon(page: page, size: size)
    case .extension(let id):
      ExtensionIcon(url: model.extensions.first { $0.id == id }?.icon, size: size)
    }
  }
}

/// An extension's icon file, or the tile the panel shows for one without.
private struct ExtensionIcon: View {
  let url: URL?
  let size: CGFloat

  var body: some View {
    if let url, let icon = ExtensionIconImage(url: url, size: size) {
      icon
    } else {
      Glyph("square.grid.2x2.fill", pointSize: size * 0.55)
        .foregroundStyle(.white)
        .frame(width: size, height: size)
        .background(Color.gray.gradient, in: RoundedRectangle(cornerRadius: size / 4))
    }
  }
}

/// macOS's translucent sidebar background.
private struct SidebarMaterial: NSViewRepresentable {
  func makeNSView(context: Context) -> NSVisualEffectView {
    let view = NSVisualEffectView()
    view.material = .sidebar
    view.blendingMode = .behindWindow
    view.state = .followsWindowActiveState
    return view
  }

  func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// A page's symbol on its colored tile, as the sidebar and page headers draw it.
private struct PageIcon: View {
  let page: SettingsPage
  let size: CGFloat

  var body: some View {
    if let art = page.art {
      IconTile(art: art, side: size, glyphSize: size * 0.55)
    } else {
      Glyph(page.symbol, pointSize: size * 0.55)
        .foregroundStyle(.white)
        .frame(width: size, height: size)
        .background(page.color.gradient, in: RoundedRectangle(cornerRadius: size / 4))
    }
  }
}

/// The page's icon, name and what it's for, above its settings.
private struct PageHeader: View {
  let page: SettingsPage

  var body: some View {
    HStack(spacing: 12) {
      PageIcon(page: page, size: 36)
      VStack(alignment: .leading, spacing: 2) {
        Text(page.rawValue).font(
          .system(size: Metrics.settingsPageTitleFontSize, weight: .semibold))
        Text(page.summary).font(.system(size: Metrics.settingsPageSummaryFontSize))
          .foregroundStyle(.secondary)
      }
    }
  }
}

/// A scrolling page with the config's load error on top, for every page but Applications,
/// whose long list scrolls on its own.
private struct PageScroll<Content: View>: View {
  @Bindable var model: SettingsModel
  @ViewBuilder let content: Content

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        LoadErrorBanner(model: model)
        content
      }
      .padding(.horizontal, 28)
      // Clear of the title bar, which the content runs under.
      .padding(.top, 44)
      .padding(.bottom, 28)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .thinScroller()
  }
}

private struct LoadErrorBanner: View {
  @Bindable var model: SettingsModel

  var body: some View {
    if let loadError = model.loadError {
      Label {
        Text(loadError)
      } icon: {
        Glyph("exclamationmark.triangle.fill", pointSize: 12)
      }
      .font(.system(size: Metrics.settingsBannerFontSize))
      .foregroundStyle(.red)
    }
  }
}

private struct GeneralPage: View {
  @Bindable var model: SettingsModel
  @State private var inputSources: [InputSource.Option] = []

  /// The enabled sources, plus a saved one that was since disabled, so the picker never goes blank.
  private var inputSourceOptions: [InputSource.Option] {
    guard let id = model.config.inputSource, !inputSources.contains(where: { $0.id == id }) else {
      return inputSources
    }
    return inputSources + [InputSource.Option(id: id, name: "\(id) (not enabled)")]
  }

  var body: some View {
    Card {
      SettingRow(
        title: SettingText.launchAtLogin.title, description: SettingText.launchAtLogin.detail
      ) {
        Toggle("Launch at Login", isOn: $model.config.launchAtLogin)
          .toggleStyle(.switch)
          .labelsHidden()
      }
      Divider()
      SettingRow(
        title: SettingText.hotkey.title, description: SettingText.hotkey.detail
      ) {
        HotkeyRecorder(target: .launcher, model: model, clearable: false)
      }
      Divider()
      SettingRow(
        title: SettingText.inputSource.title, description: SettingText.inputSource.detail
      ) {
        Picker("Auto-switch Input Source", selection: $model.config.inputSource) {
          Text("Off").tag(String?.none)
          ForEach(inputSourceOptions) { Text($0.name).tag(Optional($0.id)) }
        }
        .labelsHidden()
        .fixedSize()
        // Read on each visit, so a source enabled meanwhile shows up.
        .onAppear { inputSources = InputSource.selectable() }
      }
      Divider()
      SettingRow(title: SettingText.pinnedRows.title, description: SettingText.pinnedRows.detail) {
        Picker(SettingText.pinnedRows.title, selection: $model.config.pinnedRows) {
          Text("Above Favorites").tag(PinnedRows.aboveFavorites)
          Text("Below Favorites").tag(PinnedRows.belowFavorites)
        }
        .labelsHidden()
        .fixedSize()
      }
    }
    CardHeading(title: SettingText.appearance.title)
    Card {
      BackdropRow(model: model)
    }
    Card {
      SettingRow(
        title: SettingText.configFile.title, description: SettingText.configFile.detail,
        detail: (model.configURL.path as NSString).abbreviatingWithTildeInPath
      ) {
        HStack(spacing: 8) {
          Button("Show in Finder") {
            NSWorkspace.shared.activateFileViewerSelecting([model.configURL])
          }
          Button("Open in Editor") { NSWorkspace.shared.open(model.configURL) }
            .buttonStyle(.borderedProminent)
        }
      }
    }
  }
}

/// Ripcord's icon, name and version, and the update check under them, as Raycast's About.
private struct AboutPage: View {
  @Bindable var model: SettingsModel

  /// Empty in a bare `swift run`, which has no bundle.
  private var version: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
  }

  var body: some View {
    VStack(spacing: 4) {
      Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 72, height: 72)
      Text("Ripcord").font(.system(size: Metrics.settingsAboutNameFontSize, weight: .bold))
      Text(version).font(.system(size: Metrics.settingsPageSummaryFontSize))
        .foregroundStyle(.secondary)
        .textSelection(.enabled)
    }
    .frame(maxWidth: .infinity)
    // Not in a copy Nix installed, which Nix updates.
    if let updater = model.updater, updater.isAvailable {
      CardHeading(title: "Updates")
      Card {
        SettingRow(title: SettingText.checkForUpdatesNow.title, description: "v\(version)") {
          Button("Check Now") { updater.checkForUpdates() }
        }
        Divider()
        SettingRow(
          title: SettingText.checkForUpdates.title, description: SettingText.checkForUpdates.detail
        ) {
          Toggle("Check for Updates Automatically", isOn: Bindable(updater).checksAutomatically)
            .toggleStyle(.switch)
            .labelsHidden()
        }
      }
    }
  }
}

private struct QuicklinksPage: View {
  @Bindable var model: SettingsModel

  var body: some View {
    HStack {
      Spacer()
      Button {
        model.config.quicklinks.append(Quicklink(name: "", url: ""))
      } label: {
        Label {
          Text("Add Quicklink")
        } icon: {
          Glyph("plus", pointSize: 12)
        }
      }
      .buttonStyle(.borderedProminent)
    }
    Card {
      HStack(spacing: 10) {
        Text("Name").frame(width: 170, alignment: .leading)
        Text("Keyword").frame(width: 90, alignment: .leading)
        Text("URL").frame(maxWidth: .infinity, alignment: .leading)
        Color.clear.frame(width: 24)
      }
      .font(.system(size: Metrics.settingsColumnHeadingFontSize))
      .foregroundStyle(.secondary)
      .padding(.horizontal, 16)
      .padding(.vertical, 10)
      if model.config.quicklinks.isEmpty {
        Divider()
        Text("No Quicklinks yet. Add one to search a site from the panel.")
          .font(.system(size: Metrics.settingsEmptyFontSize))
          .foregroundStyle(.secondary)
          .padding(16)
      }
      ForEach(model.config.quicklinks.indices, id: \.self) { index in
        Divider()
        QuicklinkRow(link: link(at: index)) {
          if model.config.quicklinks.indices.contains(index) {
            model.config.quicklinks.remove(at: index)
          }
        }
      }
    }
    // Their hotkeys and on/off switches; the Keyword above is their alias, so no Alias column.
    let shortcuts =
      Search.catalog(apps: [], quicklinks: model.config.quicklinks)
      .first { $0.title == "Quicklinks" }?.entries ?? []
    if !shortcuts.isEmpty {
      ShortcutsCard(
        title: "Shortcuts", entries: shortcuts, model: model, page: .quicklinks, showsAlias: false)
    }
  }

  /// Bounds-checked, because SwiftUI can still render a row for a link that was just removed.
  private func link(at index: Int) -> Binding<Quicklink> {
    Binding {
      model.config.quicklinks.indices.contains(index)
        ? model.config.quicklinks[index] : Quicklink(name: "", url: "")
    } set: { newValue in
      if model.config.quicklinks.indices.contains(index) {
        model.config.quicklinks[index] = newValue
      }
    }
  }
}

private struct QuicklinkRow: View {
  @Binding var link: Quicklink
  let onDelete: () -> Void

  var body: some View {
    HStack(spacing: 10) {
      TextField("Name", text: $link.name)
        .frame(width: 170)
      TextField(
        "Keyword",
        text: Binding {
          link.keyword ?? ""
        } set: {
          link.keyword = $0.isEmpty ? nil : $0
        }
      )
      .frame(width: 90)
      TextField("https://example.com/search?q={query}", text: $link.url)
        .font(.system(size: Metrics.settingsURLFontSize, design: .monospaced))
      Button(action: onDelete) {
        Glyph("minus.circle")
      }
      .buttonStyle(.borderless)
      .foregroundStyle(.secondary)
      .accessibilityLabel("Delete \(link.name.isEmpty ? "Quicklink" : link.name)")
      .frame(width: 24)
    }
    .textFieldStyle(.roundedBorder)
    .font(.system(size: Metrics.settingsRowFontSize))
    .padding(.horizontal, 16)
    .padding(.vertical, 8)
  }
}

/// A page's commands, each with its alias, hotkey and on/off switch.
private struct CommandsList: View {
  @Bindable var model: SettingsModel
  let page: SettingsPage

  var body: some View {
    let keys = page.commandKeys ?? []
    let entries = Search.catalog(apps: [], quicklinks: []).flatMap(\.entries).filter {
      if case .item(let key) = $0.target { keys.contains(key) } else { false }
    }
    ShortcutsCard(title: "Commands", entries: entries, model: model, page: page)
  }
}

/// An installed extension's page, as Raycast's settings show a store extension's: its icon,
/// name and description, a switch for the whole of it and a ⋯ menu, its Options (preferences)
/// and its commands.
private struct ExtensionPage: View {
  let installed: InstalledExtension
  @Bindable var model: SettingsModel
  /// After Uninstall, which leaves no page to show.
  let onUninstalled: () -> Void
  @State private var confirmingUninstall = false
  @State private var uninstallError: String?

  private var manifest: ExtensionManifest { installed.manifest }
  private var readme: URL? {
    let url = installed.folder.appending(path: "README.md")
    return FileManager.default.fileExists(atPath: url.path) ? url : nil
  }
  /// Linked in, as one being written is: Uninstall takes away the link only.
  private var isLinked: Bool {
    var path = installed.folder.path(percentEncoded: false)
    while path.count > 1, path.hasSuffix("/") { path.removeLast() }
    return (try? FileManager.default.destinationOfSymbolicLink(atPath: path)) != nil
  }

  var body: some View {
    PageScroll(model: model) {
      HStack(alignment: .top, spacing: 12) {
        ExtensionIcon(url: installed.icon, size: 36)
        VStack(alignment: .leading, spacing: 2) {
          Text(manifest.title).font(
            .system(size: Metrics.settingsPageTitleFontSize, weight: .semibold))
          if let description = manifest.description {
            Text(description).font(.system(size: Metrics.settingsPageSummaryFontSize))
              .foregroundStyle(.secondary)
          }
          let about = [manifest.version, manifest.author].compactMap(\.self)
          if !about.isEmpty {
            Text(about.joined(separator: " · "))
              .font(.system(size: Metrics.settingsRowDescriptionFontSize))
              .foregroundStyle(.tertiary)
          }
        }
        Spacer(minLength: 16)
        Menu {
          Button("View README") { readme.map { _ = NSWorkspace.shared.open($0) } }
            .disabled(readme == nil)
          Button("Show in Finder") {
            NSWorkspace.shared.activateFileViewerSelecting([installed.folder])
          }
          Divider()
          Button("Uninstall Extension…", role: .destructive) { confirmingUninstall = true }
        } label: {
          Glyph("ellipsis", pointSize: 14)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .fixedSize()
        Toggle(
          "On",
          isOn: Binding(
            get: { model.isEnabled(.item(installed.settingsKey)) },
            set: { model.setEnabled($0, for: .item(installed.settingsKey)) })
        )
        .labelsHidden()
        .toggleStyle(.switch)
      }
      if !Privileged.commands(of: manifest).isEmpty {
        PrivilegedSettings(manifest: manifest, model: model)
      }
      if let preferences = manifest.preferences, !preferences.isEmpty {
        Card {
          // Headed as the commands below are, as Raycast heads an extension's.
          Text("Options")
            .font(.system(size: Metrics.settingsColumnHeadingFontSize))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
          ForEach(Array(preferences.enumerated()), id: \.offset) { index, preference in
            Divider()
            SettingRow(
              title: preference.title ?? preference.name,
              description: preference.description ?? ""
            ) {
              if preference.type == "app" {
                let path = model.preference(preference.name, of: installed.id) ?? ""
                AppDropdown(
                  app: path.isEmpty ? nil : URL(fileURLWithPath: path), noneLabel: "–",
                  width: 280, model: model
                ) {
                  model.setPreference($0?.path ?? "", preference.name, of: installed.id)
                }
              } else if preference.type == "number" {
                let value = Binding(
                  get: {
                    Int(model.preference(preference.name, of: installed.id) ?? "")
                      ?? Int(preference.default ?? "") ?? preference.min ?? 0
                  },
                  set: { model.setPreference(String($0), preference.name, of: installed.id) })
                // A manifest whose max is under its min still draws.
                let low = preference.min ?? 0
                Stepper(
                  "\(value.wrappedValue)", value: value,
                  in: low...max(low, preference.max ?? 99))
              } else if preference.type == "checkbox" {
                Toggle(
                  preference.title ?? preference.name,
                  isOn: Binding(
                    get: {
                      (model.preference(preference.name, of: installed.id) ?? preference.default)
                        == "true"
                    },
                    set: {
                      model.setPreference(
                        $0 ? "true" : "false", preference.name, of: installed.id)
                    })
                )
                .labelsHidden()
                .toggleStyle(.switch)
              } else if preference.type == "folders" {
                EmptyView()
              } else if preference.type == "dropdown", let choices = preference.data {
                Picker(
                  "",
                  selection: Binding(
                    get: {
                      model.preference(preference.name, of: installed.id) ?? preference.default
                        ?? ""
                    },
                    set: { model.setPreference($0, preference.name, of: installed.id) })
                ) {
                  ForEach(choices, id: \.value) { Text($0.title).tag($0.value) }
                }
                .labelsHidden()
                .frame(width: 280, alignment: .trailing)
              } else {
                TextField(
                  preference.default ?? "",
                  text: Binding(
                    get: { model.preference(preference.name, of: installed.id) ?? "" },
                    set: { model.setPreference($0, preference.name, of: installed.id) })
                )
                .textFieldStyle(.roundedBorder)
                .frame(width: 280)
              }
            }
            if preference.type == "folders" {
              // Its folders under its row, with Add Folder…, as Script Commands lists its own.
              FolderList(
                folders: Binding(
                  get: {
                    ExtensionCommand.folders(
                      model.preference(preference.name, of: installed.id) ?? preference.default
                        ?? "")
                  },
                  set: {
                    model.setPreference(
                      $0.joined(separator: ", "), preference.name, of: installed.id)
                  }))
            }
          }
        }
      }
      ShortcutsCard(
        title: "Commands",
        entries: installed.commands.map {
          CatalogEntry(
            target: .item($0.settingsKey), title: $0.command.title, kind: .command, appURL: nil)
        }, model: model, page: .applications, extensionIcon: .some(installed.icon))
    }
    .alert("Uninstall “\(manifest.title)”?", isPresented: $confirmingUninstall) {
      Button("Uninstall", role: .destructive, action: uninstall)
      Button("Cancel", role: .cancel) {}
    } message: {
      Text(
        isLinked
          ? "Its link in ~/.config/ripcord/extensions is removed; the folder it links to stays."
          : "Its folder moves to the Trash.")
    }
    .alert(
      "Couldn't uninstall “\(manifest.title)”",
      isPresented: Binding(get: { uninstallError != nil }, set: { if !$0 { uninstallError = nil } })
    ) {
      Button("OK") { uninstallError = nil }
    } message: {
      Text(uninstallError ?? "")
    }
  }

  private func uninstall() {
    model.onStopExtension(installed.id)
    do {
      try ExtensionCommand.uninstall(installed.folder)
      model.rescanExtensions()
      onUninstalled()
    } catch {
      uninstallError = error.localizedDescription
    }
  }
}

/// Column headings over rows of a page's items.
private struct ShortcutsCard: View {
  let title: String
  let entries: [CatalogEntry]
  @Bindable var model: SettingsModel
  let page: SettingsPage
  var showsAlias = true
  /// An extension's rows show its icon (nil: the tile for one without) rather than the page's.
  var extensionIcon: URL?? = nil

  var body: some View {
    Card {
      ShortcutsHeading(title: title, showsAlias: showsAlias)
      ForEach(entries) { entry in
        Divider()
        ShortcutRow(
          entry: entry, model: model, page: page, showsAlias: showsAlias,
          extensionIcon: extensionIcon)
      }
    }
  }
}

private struct ShortcutsHeading: View {
  let title: String
  var showsAlias = true

  var body: some View {
    HStack(spacing: 10) {
      Text(title).frame(maxWidth: .infinity, alignment: .leading)
      if showsAlias { Text("Alias").frame(width: 110, alignment: .leading) }
      Text("Hotkey").frame(width: 170, alignment: .leading)
      Text("On").frame(width: 24)
    }
    .font(.system(size: Metrics.settingsColumnHeadingFontSize))
    .foregroundStyle(.secondary)
    .padding(.horizontal, 14)
    .padding(.vertical, 8)
  }
}

/// Every app, in a List: it reuses its rows, so a few hundred scroll smoothly where a stack of
/// them all, each with fields and an icon, stuttered.
private struct ApplicationsPage: View {
  @Bindable var model: SettingsModel
  @State private var filter = ""

  private var entries: [CatalogEntry] {
    filter.isEmpty
      ? model.appEntries
      : model.appEntries.filter {
        $0.title.localizedCaseInsensitiveContains(filter)
          || model.alias(of: $0.target).localizedCaseInsensitiveContains(filter)
      }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      LoadErrorBanner(model: model)
      HStack(alignment: .center) {
        PageHeader(page: .applications)
        Spacer(minLength: 16)
        TextField("Search apps", text: $filter)
          .textFieldStyle(.roundedBorder)
          .frame(width: 180)
      }
      VStack(spacing: 0) {
        ShortcutsHeading(title: "Application")
        Divider()
        List(entries) { entry in
          ShortcutRow(entry: entry, model: model, page: .applications)
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .thinScroller()
      }
      .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 14))
      .clipShape(RoundedRectangle(cornerRadius: 14))
    }
    .padding(.horizontal, 28)
    .padding(.top, 44)
    .padding(.bottom, 20)
    .onAppear { if model.apps.isEmpty { model.loadApps() } }
  }
}

private struct ShortcutRow: View {
  let entry: CatalogEntry
  @Bindable var model: SettingsModel
  let page: SettingsPage
  var showsAlias = true
  var extensionIcon: URL?? = nil

  var body: some View {
    HStack(spacing: 10) {
      icon.frame(width: 20, height: 20)
      Text(entry.title)
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
      // Drawn by SwiftUI until clicked: an AppKit text field, button and checkbox in every row
      // made scrolling a few hundred apps stutter.
      if showsAlias {
        AliasField(target: entry.target, model: model)
          .frame(width: 110)
      }
      HotkeyRecorder(target: entry.target, model: model)
        .frame(width: 170, alignment: .leading)
      Checkbox(isOn: model.isEnabled(entry.target)) {
        model.setEnabled(!model.isEnabled(entry.target), for: entry.target)
      }
      .frame(width: 24)
    }
    .font(.system(size: Metrics.settingsRowFontSize))
    .padding(.horizontal, 14)
    .frame(height: 36)
  }

  @ViewBuilder private var icon: some View {
    if let appURL = entry.appURL {
      Image(nsImage: appIcon(appURL)).resizable()
    } else if let extensionIcon {
      ExtensionIcon(url: extensionIcon, size: 20)
    } else {
      PageIcon(page: page, size: 20)
    }
  }

}

/// An alias shown as text, turning into a field when clicked. Saved as typed: switching pages
/// or closing the window doesn't take focus, so waiting for focus to leave could drop the edit.
private struct AliasField: View {
  let target: HotkeyTarget
  @Bindable var model: SettingsModel

  private var isEditing: Bool { model.editingAlias == target }

  var body: some View {
    let alias = model.alias(of: target)
    Group {
      if isEditing {
        // The panel's bare AppKit field: no white well, and it takes focus as it appears.
        SearchField(
          text: alias, placeholder: "Alias", fontSize: 13,
          onChange: { model.setAlias($0, for: target) },
          onCommand: { command in
            switch command {
            case .submit, .cancel: model.editingAlias = nil
            default: break
            }
          },
          onEnd: { if model.editingAlias == target { model.editingAlias = nil } })
      } else {
        // A plain button: drawn by SwiftUI, yet reachable with Tab and Full Keyboard Access.
        Button {
          model.stopRecording()
          model.editingAlias = target
        } label: {
          Text(alias.isEmpty ? "Alias" : alias)
            .foregroundStyle(alias.isEmpty ? .tertiary : .primary)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .accessibilityLabel(alias.isEmpty ? "Add alias" : "Alias \(alias)")
      }
    }
    .settingsCell(isActive: isEditing)
  }
}

extension View {
  /// The alias and hotkey cells' shared shape: bare until active, then an outlined pill, as
  /// Raycast draws a field being edited.
  fileprivate func settingsCell(isActive: Bool) -> some View {
    padding(.horizontal, 9)
      .frame(height: 28)
      .background(
        Color.primary.opacity(isActive ? 0.04 : 0), in: RoundedRectangle(cornerRadius: 8)
      )
      .overlay {
        if isActive {
          RoundedRectangle(cornerRadius: 8).strokeBorder(
            Color.primary.opacity(0.28), lineWidth: 1.5)
        }
      }
  }
}

/// A checkbox SwiftUI draws itself, for the same reason as AliasField.
private struct Checkbox: View {
  let isOn: Bool
  let onToggle: () -> Void

  var body: some View {
    Button(action: onToggle) {
      Glyph(isOn ? "checkmark.square.fill" : "square", pointSize: 15)
        .foregroundStyle(isOn ? Color.accentColor : .secondary)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Enabled")
    .accessibilityValue(isOn ? "On" : "Off")
  }
}

/// Click to record: the next key press with a modifier becomes the hotkey.
struct HotkeyRecorder: View {
  let target: HotkeyTarget
  @Bindable var model: SettingsModel
  var clearable = true

  var body: some View {
    let spec = model.hotkey(of: target)
    let isRecording = model.recordingTarget == target
    VStack(alignment: .leading, spacing: 2) {
      HStack(spacing: 4) {
        Button {
          isRecording ? model.stopRecording() : model.startRecording(for: target)
        } label: {
          HStack(spacing: 4) {
            if isRecording {
              Text("Press keys…").foregroundStyle(.secondary)
            } else if let keycaps = spec.flatMap(Hotkey.init)?.keycaps {
              ForEach(Array(keycaps.enumerated()), id: \.offset) { Keycap($0.element) }
            } else {
              Text(spec ?? "Add Hotkey").foregroundStyle(.tertiary)
            }
          }
          .contentShape(Rectangle())
        }
        // Plain and SwiftUI-drawn, like the alias beside it; recording shows as its soft fill.
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .settingsCell(isActive: isRecording)
        .accessibilityLabel(
          isRecording ? "Recording hotkey" : "Record hotkey, currently \(spec ?? "none")")
        if clearable, spec != nil, !isRecording {
          Button {
            model.setHotkey(nil, for: target)
          } label: {
            Glyph("xmark.circle.fill")
          }
          .buttonStyle(.borderless)
          .foregroundStyle(.tertiary)
          .accessibilityLabel("Remove hotkey")
        }
        if model.failedHotkeys.contains(target) {
          // A double tap fails only for want of Accessibility.
          let reason =
            spec.flatMap(Hotkey.init)?.isDoubleTap == true
            ? "Needs Accessibility, on the Permissions page" : "macOS refused this hotkey"
          Glyph("exclamationmark.triangle.fill")
            .foregroundStyle(.orange)
            .help(reason + ".")
            .accessibilityLabel(reason)
        }
      }
      if let message = model.recorderMessage, message.target == target {
        Text(message.text).font(.system(size: Metrics.hotkeyRecorderMessageFontSize))
          .foregroundStyle(.orange)
      }
    }
  }
}

/// The panel's backdrop shader: Off, the built-in ones and the shaders folder's files, with why
/// the chosen one isn't drawing when it doesn't compile.
private struct BackdropRow: View {
  @Bindable var model: SettingsModel

  /// What can be chosen; a setting whose file is gone stays listed, so the picker never goes
  /// blank.
  private var choices: [String] {
    let found = Backdrop.choices(in: LauncherController.shadersFolder)
    return found.contains(model.config.backdrop) ? found : found + [model.config.backdrop]
  }

  var body: some View {
    SettingRow(
      title: SettingText.backdrop.title,
      description: SettingText.backdrop.detail,
      detail: model.backdropError.map { "Not drawing: \($0)" }
    ) {
      HStack(spacing: 8) {
        Button("Open Folder") {
          let folder = LauncherController.shadersFolder
          try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
          NSWorkspace.shared.open(folder)
        }
        .fixedSize()
        Picker(SettingText.backdrop.title, selection: $model.config.backdrop) {
          ForEach(choices, id: \.self) { Text(Self.title(of: $0)).tag($0) }
        }
        .labelsHidden()
        .fixedSize()
      }
    }
  }

  private static func title(of choice: String) -> String {
    choice == Backdrop.off ? "Off" : choice.hasSuffix(".metal") ? choice : choice.capitalized
  }
}

/// How long and how many Clipboard History keeps, and Clear History, as Raycast's settings.
private struct ClipboardHistorySettings: View {
  @Bindable var model: SettingsModel

  var body: some View {
    Card {
      SettingRow(
        title: SettingText.keepHistoryFor.title, description: SettingText.keepHistoryFor.detail
      ) {
        Picker(
          SettingText.keepHistoryFor.title, selection: $model.config.clipboardHistory.keepFor
        ) {
          ForEach(ClipboardSettings.Retention.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        .labelsHidden()
        .fixedSize()
      }
      Divider()
      SettingRow(title: SettingText.maxEntries.title, description: SettingText.maxEntries.detail) {
        Picker(SettingText.maxEntries.title, selection: $model.config.clipboardHistory.maxEntries) {
          // One set in the file by hand stays listed, so the picker never goes blank.
          let counts = Set(
            ClipboardSettings.entryCounts + [model.config.clipboardHistory.maxEntries])
          ForEach(counts.sorted(), id: \.self) {
            Text($0 == ClipboardSettings.unlimitedEntries ? "Unlimited" : $0.formatted()).tag($0)
          }
        }
        .labelsHidden()
        .fixedSize()
      }
      Divider()
      SettingRow(
        title: SettingText.clearHistory.title, description: SettingText.clearHistory.detail
      ) {
        Button("Clear History…", role: .destructive, action: confirmClear)
      }
    }
    Card {
      SettingRow(
        title: SettingText.textRecognition.title, description: SettingText.textRecognition.detail
      ) {
        Toggle(
          SettingText.textRecognition.title, isOn: $model.config.clipboardHistory.textRecognition
        )
        .toggleStyle(.switch)
        .labelsHidden()
      }
      Divider()
      SettingRow(
        title: SettingText.recognitionMode.title, description: SettingText.recognitionMode.detail
      ) {
        Picker(
          SettingText.recognitionMode.title,
          selection: $model.config.clipboardHistory.recognitionMode
        ) {
          ForEach(ClipboardSettings.RecognitionMode.allCases, id: \.self) {
            Text($0.title).tag($0)
          }
        }
        .labelsHidden()
        .fixedSize()
        .disabled(!model.config.clipboardHistory.textRecognition)
      }
    }
    Card {
      SettingRow(
        title: SettingText.clipboardPrimaryAction.title,
        description: SettingText.clipboardPrimaryAction.detail
      ) {
        Picker(
          SettingText.clipboardPrimaryAction.title,
          selection: $model.config.clipboardHistory.primaryAction
        ) {
          ForEach(ClipboardSettings.PrimaryAction.allCases, id: \.self) {
            Text($0.title).tag($0)
          }
        }
        .labelsHidden()
        .fixedSize()
      }
      Divider()
      SettingRow(
        title: SettingText.preferPlainText.title, description: SettingText.preferPlainText.detail
      ) {
        Toggle(
          SettingText.preferPlainText.title, isOn: $model.config.clipboardHistory.preferPlainText
        )
        .toggleStyle(.switch)
        .labelsHidden()
      }
      Divider()
      SettingRow(
        title: SettingText.showLinkPreviews.title, description: SettingText.showLinkPreviews.detail
      ) {
        Toggle(
          SettingText.showLinkPreviews.title,
          isOn: $model.config.clipboardHistory.showLinkPreviews
        )
        .toggleStyle(.switch)
        .labelsHidden()
      }
      Divider()
      SettingRow(
        title: SettingText.updateAfterAction.title,
        description: SettingText.updateAfterAction.detail
      ) {
        Toggle(
          SettingText.updateAfterAction.title,
          isOn: $model.config.clipboardHistory.updateAfterAction
        )
        .toggleStyle(.switch)
        .labelsHidden()
      }
    }
    DisabledAppsCard(
      item: SettingText.clipboardDisabledApps,
      apps: $model.config.clipboardHistory.disabledApps)
  }

  /// Asked first, as Delete All Entries in the panel is: the entries have no undo.
  private func confirmClear() {
    let confirmed = ModalAlert.run(
      title: "Delete All Entries?",
      message: "Every entry but the pinned ones is deleted. This can't be undone.",
      art: BuiltinCommand.clipboardHistory.art, cancelTitle: "Cancel", confirmTitle: "Delete All",
      isDestructive: true)
    if confirmed { model.onClearClipboard() }
  }
}

/// Keyword expansion, the main settings Raycast's Snippets have.
private struct SnippetExpansionSettings: View {
  @Binding var expansion: SnippetExpansion

  var body: some View {
    Card {
      SettingRow(
        title: SettingText.snippetExpansion.title,
        description: SettingText.snippetExpansion.detail
          // It needs the permission pasting does; said here, where it would silently do nothing.
          + (AXIsProcessTrusted() ? "" : " Needs Accessibility, on the Permissions page.")
      ) {
        Toggle(SettingText.snippetExpansion.title, isOn: $expansion.isEnabled)
          .toggleStyle(.switch)
          .labelsHidden()
      }
      Group {
        Divider()
        SettingRow(
          title: SettingText.expansionMode.title, description: SettingText.expansionMode.detail
        ) {
          Picker(SettingText.expansionMode.title, selection: $expansion.mode) {
            ForEach(SnippetExpansion.Mode.allCases, id: \.self) { Text($0.title).tag($0) }
          }
          .labelsHidden()
          .fixedSize()
        }
        Divider()
        SettingRow(
          title: SettingText.expandWithinWords.title,
          description: SettingText.expandWithinWords.detail
        ) {
          Toggle(SettingText.expandWithinWords.title, isOn: $expansion.expandsWithinWords)
            .toggleStyle(.switch)
            .labelsHidden()
        }
        Divider()
        SettingRow(
          title: SettingText.overrideSystemSnippets.title,
          description: SettingText.overrideSystemSnippets.detail
        ) {
          Toggle(
            SettingText.overrideSystemSnippets.title, isOn: $expansion.overridesSystemSnippets
          )
          .toggleStyle(.switch)
          .labelsHidden()
        }
        Divider()
        SettingRow(
          title: SettingText.injectionDelay.title, description: SettingText.injectionDelay.detail
        ) {
          Picker(SettingText.injectionDelay.title, selection: $expansion.injectionDelay) {
            ForEach(SnippetExpansion.InjectionDelay.allCases, id: \.self) {
              Text($0.title).tag($0)
            }
          }
          .labelsHidden()
          .fixedSize()
        }
        Divider()
        SettingRow(
          title: SettingText.responseTime.title, description: SettingText.responseTime.detail
        ) {
          Picker(SettingText.responseTime.title, selection: $expansion.responseTime) {
            ForEach(SnippetExpansion.ResponseTime.allCases, id: \.self) { Text($0.title).tag($0) }
          }
          .labelsHidden()
          .fixedSize()
        }
        Divider()
        SettingRow(
          title: SettingText.completionSound.title, description: SettingText.completionSound.detail
        ) {
          Toggle(SettingText.completionSound.title, isOn: $expansion.completionSound)
            .toggleStyle(.switch)
            .labelsHidden()
        }
      }
      .disabled(!expansion.isEnabled)
    }
    DisabledAppsCard(item: SettingText.disabledApps, apps: $expansion.disabledApps)
      .disabled(!expansion.isEnabled)
    Card {
      SettingRow(
        title: SettingText.snippetDeleteWarning.title,
        description: SettingText.snippetDeleteWarning.detail
      ) {
        Toggle(SettingText.snippetDeleteWarning.title, isOn: $expansion.showDeleteWarning)
          .labelsHidden()
          .toggleStyle(.switch)
      }
    }
  }
}

/// Apps a feature leaves alone, by bundle ID, each removable, and Add Application… under them:
/// Snippets' and Clipboard History's Disabled Applications.
private struct DisabledAppsCard: View {
  let item: SettingsSearch.Item
  @Binding var apps: [String]

  var body: some View {
    Card {
      SettingRow(title: item.title, description: item.detail) { EmptyView() }
      ForEach(apps, id: \.self) { id in
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
        Divider()
        HStack {
          if let url { Image(nsImage: appIcon(url)) }
          // An app that isn't installed shows by its bundle ID.
          Text(url.map { FileManager.default.displayName(atPath: $0.path) } ?? id)
            .font(.system(size: Metrics.settingsRowFontSize))
          Spacer()
          Button {
            apps = apps.filter { $0 != id }
          } label: {
            Glyph("minus.circle")
          }
          .buttonStyle(.borderless)
          .foregroundStyle(.secondary)
          .accessibilityLabel("Remove \(id)")
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 8)
      }
      Divider()
      HStack {
        Spacer()
        Button("Add Application…", action: addApp)
      }
      .padding(.horizontal, 18)
      .padding(.vertical, 10)
    }
  }

  private func addApp() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.application]
    panel.directoryURL = URL(filePath: "/Applications")
    panel.prompt = "Add"
    guard panel.runModal() == .OK, let url = panel.url,
      let id = Bundle(url: url)?.bundleIdentifier, !apps.contains(id)
    else { return }
    apps = apps + [id]
  }
}

/// A card's folders, each removable, and Add Folder… under them: Script Commands' and an extension's
/// preference of type `folders`.
private struct FolderList: View {
  @Binding var folders: [String]

  var body: some View {
    ForEach(Array(folders.enumerated()), id: \.offset) { index, folder in
      Divider()
      HStack {
        Glyph("folder").foregroundStyle(.secondary)
        Text(folder).font(.system(size: Metrics.settingsFolderFontSize, design: .monospaced))
        Spacer()
        Button {
          folders = folders.enumerated().filter { $0.offset != index }.map(\.element)
        } label: {
          Glyph("minus.circle")
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.secondary)
        .accessibilityLabel("Remove \(folder)")
      }
      .padding(.horizontal, 18)
      .padding(.vertical, 8)
    }
    Divider()
    HStack {
      Spacer()
      Button("Add Folder…", action: addFolder)
    }
    .padding(.horizontal, 18)
    .padding(.vertical, 10)
  }

  private func addFolder() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.prompt = "Add"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    // Kept with ~, so the config reads the same on another account.
    let path = Search.tildePath(url.path, home: NSHomeDirectory())
    if !folders.contains(path) { folders = folders + [path] }
  }
}

/// App icons at 20pt, drawn once each from the full icon (up to 1024px), so a list of them
/// scrolls without scaling a big image per row. NSCache is thread-safe, and the icons are
/// rendered off the main thread before a list needs them.
nonisolated(unsafe) private let appIcons = NSCache<NSString, NSImage>()

nonisolated func appIcon(_ app: URL) -> NSImage {
  if let cached = appIcons.object(forKey: app.path as NSString) { return cached }
  let full = NSWorkspace.shared.icon(forFile: app.path)
  // 2× for Retina.
  let side = 40
  let small = NSImage(size: NSSize(width: 20, height: 20))
  if let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
    bytesPerRow: 0, bitsPerPixel: 0)
  {
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    full.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
    NSGraphicsContext.restoreGraphicsState()
    small.addRepresentation(bitmap)
  }
  appIcons.setObject(small, forKey: app.path as NSString)
  return small
}

/// An app, picked from a dropdown of the installed apps, for an extension's preference of type
/// `app`.
private struct AppDropdown: View {
  let app: URL?
  let noneLabel: String
  let width: CGFloat
  @Bindable var model: SettingsModel
  let onPick: (URL?) -> Void
  @State private var isPicking = false

  var body: some View {
    Button {
      isPicking.toggle()
    } label: {
      HStack(spacing: 6) {
        if let app {
          Image(nsImage: appIcon(app)).resizable().frame(width: 18, height: 18)
          Text(app.deletingPathExtension().lastPathComponent)
        } else {
          Text(noneLabel).foregroundStyle(.secondary)
        }
        Spacer(minLength: 6)
        Glyph("chevron.up.chevron.down", pointSize: 10)
          .foregroundStyle(.secondary)
      }
      .lineLimit(1)
      .padding(.horizontal, 10)
      // One width for every row, so the dropdowns line up whatever app each names.
      .frame(width: width, height: 28)
      .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
      .contentShape(RoundedRectangle(cornerRadius: 7))
    }
    .buttonStyle(.plain)
    .popover(isPresented: $isPicking, arrowEdge: .bottom) {
      AppPicker(model: model, noneLabel: noneLabel) { picked in
        onPick(picked)
        isPicking = false
      }
      // Frosted, between the default glass that let what's behind wash out the names and opaque.
      .presentationBackground(.regularMaterial)
    }
  }
}

/// The installed apps, laid out like Raycast's dropdown: rounded rows with a soft highlight that
/// follows the pointer and the arrows, and the search field at the bottom, focused as it opens.
private struct AppPicker: View {
  @Bindable var model: SettingsModel
  let noneLabel: String
  let onPick: (URL?) -> Void
  @State private var query = ""
  @State private var highlighted = 0
  /// macOS's popover corner is about 20pt; rows inset 8pt round at 12pt to sit inside it evenly.
  private static let inset: CGFloat = 8
  private static let rowRadius: CGFloat = 12
  @FocusState private var isSearchFocused: Bool

  /// nil stands for the "none" row.
  private var rows: [AppEntry?] {
    let unique = Dictionary(model.apps.map { ($0.settingsKey, $0) }) { first, _ in first }.values
    let apps =
      unique
      .filter { query.isEmpty || $0.names.contains { $0.localizedStandardContains(query) } }
      .sorted { $0.names[0].localizedStandardCompare($1.names[0]) == .orderedAscending }
    return (query.isEmpty ? [nil] : []) + apps.map(Optional.some)
  }

  var body: some View {
    let rows = rows
    VStack(spacing: 0) {
      // A lazy stack with icons rendered ahead scrolls smoothly; a List brought the system
      // scroller, thick and in its own gutter when scroll bars are set to always show.
      ScrollViewReader { proxy in
        ScrollView {
          LazyVStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, app in
              row(app, isHighlighted: index == highlighted)
                .id(index)
                .onHover { if $0 { highlighted = index } }
                .onTapGesture { onPick(app?.url) }
            }
          }
          // The popover's corner radius less this inset is the rows', so the corners nest.
          .padding(Self.inset)
        }
        .thinScroller()
        .onChange(of: highlighted) { proxy.scrollTo(highlighted) }
      }
      // At the bottom, as Raycast's: the list's top and bottom corners stay clear for the thumb.
      Divider().opacity(0.5)
      TextField("Search…", text: $query)
        .textFieldStyle(.plain)
        .focused($isSearchFocused)
        .padding(.horizontal, 14)
        .frame(height: 40)
        .onChange(of: query) { highlighted = 0 }
        .onKeyPress(keys: [.downArrow, .upArrow], phases: [.down, .repeat]) { press in
          let next = highlighted + (press.key == .downArrow ? 1 : -1)
          highlighted = min(max(next, 0), max(rows.count - 1, 0))
          return .handled
        }
        .onSubmit { if rows.indices.contains(highlighted) { onPick(rows[highlighted]?.url) } }
    }
    .font(.system(size: Metrics.appPickerFontSize))
    .frame(width: 280, height: 320)
    .onAppear {
      if model.apps.isEmpty { model.loadApps() }
      DispatchQueue.main.async { isSearchFocused = true }
      prerenderIcons()
    }
    .onChange(of: model.apps) { prerenderIcons() }
  }

  /// Every icon drawn before the list asks for it, so scrolling never waits on one.
  private func prerenderIcons() {
    let urls = model.apps.map(\.url)
    Task.detached(priority: .userInitiated) { for url in urls { _ = appIcon(url) } }
  }

  private func row(_ app: AppEntry?, isHighlighted: Bool) -> some View {
    HStack(spacing: 10) {
      if let app {
        Image(nsImage: appIcon(app.url)).frame(width: 20, height: 20)
        Text(app.names[0]).lineLimit(1)
      } else {
        Text(noneLabel).foregroundStyle(.secondary)
      }
      Spacer(minLength: 0)
    }
    .padding(.horizontal, 10)
    .frame(height: 34)
    .background(
      RoundedRectangle(cornerRadius: Self.rowRadius)
        .fill(Color.primary.opacity(isHighlighted ? 0.08 : 0))
    )
    .contentShape(RoundedRectangle(cornerRadius: Self.rowRadius))
  }
}

/// Each permission with its state and a button to grant it; rechecked whenever Ripcord comes
/// back to the front, so a change made in System Settings shows up when the user returns.
private struct PermissionsCard: View {
  /// The reset note, for the Permissions page; a first run has nothing to reset.
  var showsReset = true
  @State private var statuses: [Permission: Permission.Status] = [:]

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Card {
        ForEach(Array(Permission.allCases.enumerated()), id: \.element) { index, permission in
          if index > 0 { Divider() }
          PermissionRow(permission: permission, status: statuses[permission]) {
            await refresh()
          }
        }
      }
      if showsReset {
        HStack(alignment: .firstTextBaseline) {
          Text(
            "Accessibility on but not working after an update? This resets only Accessibility and restarts Ripcord; then grant it again."
          )
          .font(.system(size: Metrics.settingsFootnoteFontSize))
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
          Spacer(minLength: 12)
          Button("Reset Accessibility") {
            Task { await Permission.resetAccessibilityAndRelaunch() }
          }
        }
        .padding(.horizontal, 4)
      }
    }
    .task { await refresh() }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification))
    { _ in Task { await refresh() } }
  }

  private func refresh() async {
    for permission in Permission.allCases {
      statuses[permission] = await permission.status()
    }
  }
}

struct PermissionRow: View {
  let permission: Permission
  let status: Permission.Status?
  let onChange: () async -> Void

  var body: some View {
    HStack(spacing: 12) {
      Glyph(permission.symbol, pointSize: 12)
        .foregroundStyle(.white)
        .frame(width: 26, height: 26)
        .background(Color.gray.gradient, in: RoundedRectangle(cornerRadius: 6))
      VStack(alignment: .leading, spacing: 2) {
        Text(permission.title).font(.system(size: Metrics.settingsRowFontSize))
        Text(permission.purpose).font(.system(size: Metrics.settingsRowDescriptionFontSize))
          .foregroundStyle(.secondary)
      }
      Spacer(minLength: 12)
      control
    }
    .padding(.horizontal, 18)
    .padding(.vertical, 12)
  }

  /// "Granted" or "Not Granted", as apps commonly put it, and the button that grants it.
  @ViewBuilder private var control: some View {
    switch status {
    case .granted:
      state("Granted", "checkmark.circle.fill", .green)
    case .denied:
      state("Not Granted", "xmark.circle.fill", .red)
      // macOS won't ask again once it's been turned down; only System Settings can change it.
      Button("Open System Settings") { permission.openSystemSettings() }
    case .notAsked:
      state("Not Granted", "xmark.circle.fill", .red)
      grantButton
    case .unknown:
      // The app isn't running, so macOS can't say; no red mark for what may well be granted.
      grantButton
    case nil:
      ProgressView().controlSize(.small)
    }
  }

  /// macOS's request; Accessibility's carries its own Open System Settings button.
  private var grantButton: some View {
    Button("Grant Access") {
      Task {
        await permission.request()
        await onChange()
      }
    }
  }

  private func state(_ text: String, _ symbol: String, _ color: Color) -> some View {
    Label {
      Text(text)
    } icon: {
      Glyph(symbol, pointSize: 12)
    }
    .font(.system(size: Metrics.permissionStateFontSize))
    .foregroundStyle(color)
    .padding(.trailing, 4)
  }
}

/// A group's name over its card, as Raycast's settings name theirs (Appearance).
private struct CardHeading: View {
  let title: String

  var body: some View {
    Text(title)
      .font(.system(size: Metrics.settingsRowFontSize, weight: .medium))
      // Over the rows' text, and closer to its card than to the one above.
      .padding(.horizontal, 18)
      .padding(.top, 6)
      .padding(.bottom, -8)
      .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// The white rounded group the settings pages are built from.
private struct Card<Content: View>: View {
  @ViewBuilder let content: Content

  var body: some View {
    // A soft gray fill rather than an outline, as Raycast's settings group their rows.
    VStack(spacing: 0) { content }
      .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 14))
  }
}

/// A title with a one-line description on the left and its control on the right.
private struct SettingRow<Control: View>: View {
  let title: String
  let description: String
  var detail: String?
  @ViewBuilder let control: Control

  var body: some View {
    HStack(spacing: 16) {
      VStack(alignment: .leading, spacing: 3) {
        Text(title).font(.system(size: Metrics.settingsRowFontSize))
        Text(description).font(.system(size: Metrics.settingsRowDescriptionFontSize))
          .foregroundStyle(.secondary)
        if let detail {
          Text(detail)
            .font(.system(size: Metrics.settingsRowDetailFontSize, design: .monospaced))
            .textSelection(.enabled)
            .padding(.top, 3)
        }
      }
      Spacer(minLength: 16)
      control
    }
    .padding(.horizontal, 18)
    .padding(.vertical, 13)
  }
}

/// An extension's `privileged:` permission, granted and removed with the administrator password.
private struct PrivilegedSettings: View {
  let manifest: ExtensionManifest
  @Bindable var model: SettingsModel
  @State private var allowed = false
  @State private var hasRule = false
  @State private var working = false

  var body: some View {
    Card {
      SettingRow(
        title: "Permission",
        description:
          "\(manifest.title) runs this as root, allowed once with your administrator password for just that.",
        detail: Privileged.commands(of: manifest).joined(separator: "\n")
      ) {
        HStack(spacing: 10) {
          Text(allowed ? "Allowed" : "Not allowed").foregroundStyle(.secondary)
          // Remove… only for Ripcord's own rule; another app's may allow the same.
          if hasRule {
            Button("Remove…") { change(allow: false) }.disabled(working)
          } else {
            Button("Allow…") { change(allow: true) }.disabled(working)
          }
        }
      }
    }
    .task { await refresh() }
  }

  private func refresh() async {
    let manifest = manifest
    allowed = await Task.detached { PrivilegedRule.isAllowed(manifest) }.value
    hasRule = PrivilegedRule.hasRule(manifest)
  }

  /// Off the main thread: macOS's password prompt waits for the user.
  private func change(allow: Bool) {
    working = true
    // What it runs is stopped and cleaned up while the rule its cleanup may need is there.
    if !allow { model.onStopExtension(manifest.name) }
    let manifest = manifest
    Task {
      _ = await Task.detached {
        allow ? PrivilegedRule.allow(manifest) : PrivilegedRule.disallow(manifest)
      }.value
      await refresh()
      working = false
    }
  }
}

/// A Window Management gap, picked from Raycast's sizes.
private struct GapRow: View {
  let item: SettingsSearch.Item
  @Binding var gap: Int

  private static let sizes = [
    ("None", 0), ("Tiny", 8), ("Small", 16), ("Medium", 32), ("Large", 64), ("Extra Large", 128),
  ]

  var body: some View {
    SettingRow(title: item.title, description: item.detail) {
      Picker(item.title, selection: $gap) {
        ForEach(Self.sizes, id: \.1) { name, points in
          Text(points == 0 ? name : "\(name) (\(points)px)").tag(points)
        }
        // One set in the file by hand stays listed, so the picker never goes blank.
        if !Self.sizes.contains(where: { $0.1 == gap }) { Text("\(gap)px").tag(gap) }
      }
      .labelsHidden()
      .fixedSize()
    }
  }
}

/// The settings Raycast keeps inside Empty Trash, Quit All Apps and Quit All Apps Except
/// Frontmost, a card each under its command's name.
private struct SystemActionSettingsCards: View {
  @Binding var settings: SystemActionSettings

  var body: some View {
    toggleCard(
      SystemAction.emptyTrash, SettingText.warnBeforeEmptyingTrash,
      $settings.warnBeforeEmptyingTrash)
    toggleCard(
      SystemAction.quitAllApps, SettingText.warnBeforeQuittingAll, $settings.warnBeforeQuittingAll)
    DisabledAppsCard(item: SettingText.quitAllExcluded, apps: $settings.quitAllExcluded)
    toggleCard(
      SystemAction.quitOtherApps, SettingText.warnBeforeQuittingOthers,
      $settings.warnBeforeQuittingOthers)
    DisabledAppsCard(item: SettingText.quitOthersExcluded, apps: $settings.quitOthersExcluded)
  }

  private func toggleCard(
    _ action: SystemAction, _ item: SettingsSearch.Item, _ isOn: Binding<Bool>
  ) -> some View {
    Card {
      SettingRow(title: item.title, description: "\(action.title): \(item.detail)") {
        Toggle(item.title, isOn: isOn).labelsHidden().toggleStyle(.switch)
      }
    }
  }
}

/// Raycast Notes' Zoom: reset, out, the scale, in. Kept where the Notes window's ⌘+ and ⌘- keep
/// it, so either sets the other.
private struct NotesZoomRow: View {
  @AppStorage(NotesWindowController.zoomKey) private var zoom = 1.0

  var body: some View {
    SettingRow(title: SettingText.notesZoom.title, description: SettingText.notesZoom.detail) {
      HStack(spacing: 6) {
        Button {
          zoom = 1
        } label: {
          Glyph("arrow.uturn.backward", pointSize: 11)
        }
        .disabled(scale == 1)
        .help("Actual Size")
        .accessibilityLabel("Actual Size")
        Button {
          zoom = NotesZoom.stepped(scale, by: -1)
        } label: {
          Glyph("minus", pointSize: 11)
        }
        .disabled(scale <= NotesZoom.range.lowerBound)
        .help("Zoom Out")
        .accessibilityLabel("Zoom Out")
        Text("\(Int((scale * 100).rounded()))%")
          .monospacedDigit()
          .frame(minWidth: 40)
        Button {
          zoom = NotesZoom.stepped(scale, by: 1)
        } label: {
          Glyph("plus", pointSize: 11)
        }
        .disabled(scale >= NotesZoom.range.upperBound)
        .help("Zoom In")
        .accessibilityLabel("Zoom In")
      }
    }
  }

  /// Never set reads as 0.
  private var scale: Double { zoom > 0 ? zoom : 1 }
}

/// Search Emoji & Symbols' Column Count, Primary Action and Emoji Skin Tone, as Raycast's.
private struct EmojiSettingsCard: View {
  @Bindable var model: SettingsModel

  var body: some View {
    Card {
      SettingRow(
        title: SettingText.emojiColumns.title, description: SettingText.emojiColumns.detail
      ) {
        Picker(SettingText.emojiColumns.title, selection: $model.config.emoji.columns) {
          ForEach(Array(EmojiSettings.columnCounts), id: \.self) { Text("\($0)").tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
      }
      Divider()
      SettingRow(
        title: SettingText.emojiPrimaryAction.title,
        description: SettingText.emojiPrimaryAction.detail
      ) {
        Picker(
          SettingText.emojiPrimaryAction.title, selection: $model.config.emoji.primaryAction
        ) {
          ForEach(ClipboardSettings.PrimaryAction.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        .labelsHidden()
        .fixedSize()
      }
      Divider()
      SettingRow(
        title: SettingText.emojiSkinTone.title, description: SettingText.emojiSkinTone.detail
      ) {
        // The raised hand in each tone, the default yellow first, as Raycast shows them.
        Picker(SettingText.emojiSkinTone.title, selection: $model.emojiSkinTone) {
          ForEach(0...5, id: \.self) { tone in
            Text(["✋", "✋🏻", "✋🏼", "✋🏽", "✋🏾", "✋🏿"][tone]).tag(tone == 0 ? nil : Optional(tone))
          }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
      }
      Divider()
      SettingRow(
        title: SettingText.disableInlineEmoji.title,
        description: SettingText.disableInlineEmoji.detail
      ) {
        Toggle(
          SettingText.disableInlineEmoji.title, isOn: $model.config.emoji.disableInlinePicker
        )
        .labelsHidden()
        .toggleStyle(.switch)
      }
    }
  }
}
