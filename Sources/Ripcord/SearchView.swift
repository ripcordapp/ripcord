import AppKit
import RipcordCore
import SwiftUI

struct SearchView: View {
  let model: LauncherModel
  let onQueryChange: (String) -> Void
  let onCommand: (SearchCommand) -> Void

  private var selectedID: String? { model.selected?.id }
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  /// Read once: a new image would load the file again as each open draws the bar (#220).
  private static let logo = Bundle.main.image(forResource: "MenuBarIcon")

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 12) {
        if let chip = model.mode.chip {
          // In the logo's place, as dupin's turns its search icon into the chip: one thing changes
          // there, and the field moves over for it. Clicked, it goes back, as ⌫ and Esc do.
          Button {
            onCommand(.back)
          } label: {
            ModeChip(symbol: chip.symbol, title: chip.title)
          }
          .buttonStyle(.plain)
          .accessibilityLabel("Back")
          .transition(
            .asymmetric(
              insertion: .opacity.combined(with: .scale(scale: 0.6, anchor: .leading)),
              removal: .opacity))
        } else if model.mode != .root {
          HoverButton {
            onCommand(.back)
          } label: {
            Glyph("chevron.left", pointSize: 15)
              .frame(width: 28, height: 28)
          }
          .accessibilityLabel("Back")
        } else if let logo = Self.logo {
          Image(nsImage: logo).renderingMode(.template).foregroundStyle(.secondary)
            .transition(.opacity)
        }
        if model.mode.isForm
          || [.scriptOutput, .extensionImage].contains(model.mode)
        {
          // Only the way back, as Raycast's forms have: the footer names the command.
          Spacer()
        } else {
          SearchField(
            text: model.query,
            placeholder: model.mode == .pick
              ? model.pickPlaceholder ?? model.mode.placeholder
              : model.mode == .extensionList
                ? model.extensionTexts.placeholder
                  ?? model.extensionTitle.map { "Search \($0)…" } ?? model.mode.placeholder
                : model.mode == .extensionCalendar
                  ? model.extensionCommand?.title ?? model.mode.placeholder
                  : model.mode.placeholder,
            sidewaysArrows: model.mode == .emoji || model.mode.isCalendar,
            shiftArrows: model.mode.isCalendar,
            // At the root too: Tab opens a command that has no fields.
            takesTab: model.argumentScript != nil || model.mode == .root,
            // Back from an argument field, it selects what it holds, as Raycast's does.
            caretAtEnd: !model.searchSelectsAll,
            onChange: onQueryChange, onCommand: onCommand,
            onFocus: {
              // Clicked too: a dropdown that had the keys gives them up.
              model.isEditingArgument = false
              model.searchSelectsAll = false
              model.argumentDropdown = nil
              model.argumentMenu = nil
            }
          )
          // A new one takes the focus back from Set Alias…'s field.
          .id(model.searchFieldID)
          .textInput()
          // As Raycast's: just as wide as what's typed, with the command's fields after it.
          .frame(width: argumentFieldsShown ? queryWidth : nil)
          if let path = model.argumentScript, let arguments = model.scriptArguments[path] {
            // Closer to the fields than to the query and a little smaller than a row's, as
            // Raycast's.
            HStack(spacing: Metrics.barSpacing) {
              if let selected = model.selected {
                ResultIcon(result: selected).scaleEffect(Metrics.barIconSize / 24)
                  .frame(width: Metrics.barIconSize, height: Metrics.barIconSize)
              }
              ArgumentFields(model: model, path: path, arguments: arguments, onCommand: onCommand)
                // Another script's fields are new ones: a focused field gone hands the focus back.
                .id(path)
            }
            Spacer(minLength: 0)
          }
          if model.mode == .clipboard {
            FilterMenu(
              model: model, icon: "line.3.horizontal.decrease", allTitle: "All Types",
              noun: "Type", items: ClipType.allCases,
              selection: model.clipType, title: \.title
            ) { onCommand(.filterClipType($0)) }
          }
          if model.mode == .snippets {
            // Only tags of listed snippets: one on a snippet without text would list nothing.
            FilterMenu(
              model: model, icon: "tag", allTitle: "All Tags", noun: "Tag",
              items: Set(model.snippets.filter { !$0.text.isEmpty }.flatMap { $0.tags ?? [] })
                .sorted {
                  $0.localizedStandardCompare($1) == .orderedAscending
                },
              selection: model.snippetTag, title: { $0 }
            ) { onCommand(.filterTag($0)) }
          }
          if model.mode == .emoji {
            FilterMenu(
              model: model, icon: "list.bullet", allTitle: "All Categories", noun: "Category",
              items: Array(model.emojiGroups.indices), selection: model.emojiCategory,
              title: { model.emojiGroups[$0] }
            ) { onCommand(.filterCategory($0)) }
          }
          if model.mode == .store {
            FilterMenu(
              model: model, icon: "list.bullet", allTitle: "All Categories", noun: "Category",
              items: model.storeCategories.map { Store.Filter.category($0) },
              selection: model.storeFilter, title: \.title, itemIcon: storeIcon,
              leading: .installed
            ) { onCommand(.filterStore($0)) }
          }
        }
      }
      .padding(.horizontal, 20)
      .frame(height: LauncherController.fieldHeight)
      .background(DragArea())
      // Only as the chip comes or goes, so other commands' lists still open at once.
      .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: model.mode.chip?.title)
      // Raycast's form has no rule under its header.
      if !model.mode.isForm { Divider().opacity(0.5) }
      if model.mode == .snippetForm {
        SnippetForm(model: model)
      } else if model.mode == .quicklinkForm {
        QuicklinkForm(model: model)
      } else if model.mode == .clipForm {
        ClipEditForm(model: model)
      } else if model.mode == .extensionForm, let form = model.extensionForm {
        ExtensionFormView(model: model, form: form)
      } else if model.mode == .scriptOutput {
        ScriptOutputView(output: model.scriptOutput)
      } else if model.mode == .extensionImage, let shown = model.extensionImage {
        // Centered, at its own size, smaller when the panel is.
        Image(nsImage: shown.image).resizable().scaledToFit()
          .frame(maxWidth: shown.image.size.width, maxHeight: shown.image.size.height)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else if model.mode.isCalendar {
        DateGrid(dates: model.dates, onCommand: onCommand)
      } else if model.sections.isEmpty, model.mode != .storeDetail, !model.isAwaitingExtension {
        EmptyState(
          query: model.query, mode: model.mode,
          storeStatus: model.storeStatus, extensionTexts: model.extensionTexts,
          storeFilter: model.storeFilter)
      } else if model.mode == .emoji {
        EmojiGrid(model: model, onCommand: onCommand)
      } else if [
        .root, .notes, .pick, .quicklinks, .scriptCommands, .runningApps, .files,
        .extensionList, .store, .storeDetail,
        .filesContent,
      ].contains(
        model.mode)
      {
        // One list for the root and these commands' lists: in a branch of its own each, it was
        // taken away and made anew, table and cells, on every switch between them.
        // The Store's details go over its list, which stays as it was scrolled for going back
        // (#394): taken away, it would be made anew at the top.
        let detail = model.mode == .storeDetail ? model.storeDetail : nil
        resultList(isCovered: detail != nil)
          .opacity(detail == nil ? 1 : 0)
          .allowsHitTesting(detail == nil)
          .accessibilityHidden(detail != nil)
          .overlay { if let detail { StoreDetailView(detail: detail) } }
      } else {
        // Raycast's layout: the list on the left, the selected item and its details on the right.
        HStack(spacing: 0) {
          resultList.frame(width: 300)
          Divider().opacity(0.5)
          if case .clip(let id, _) = model.selected?.action, let history = model.clipboard,
            let item = history.item(id)
          {
            ClipPreview(item: item, imageURL: history.imageURL(of: item))
          } else if let selected = model.selected, case .snippet(let index, _) = selected.action,
            model.snippets.indices.contains(index)
          {
            SnippetPreview(result: selected, text: model.snippets[index].text)
          } else {
            Spacer()
          }
        }
      }
    }
    // A compact Script Command's last line, above the footer, as Raycast's toast sits.
    .overlay(alignment: .bottom) {
      if let toast = model.toast {
        HStack(spacing: 8) {
          if toast.failed {
            Glyph("exclamationmark.triangle.fill", pointSize: 12).foregroundStyle(.red)
          }
          Text(toast.text).lineLimit(1).font(.system(size: Metrics.toastFontSize))
        }
        .padding(.horizontal, 14)
        .frame(height: 32)
        .glassEffect(.regular, in: Capsule())
        .padding(.bottom, LauncherController.footerHeight + 6)
      }
    }
    // Floats over the list like Raycast's footer, so rows scroll on underneath it.
    .overlay(alignment: .bottom) {
      Footer(
        selected: model.selected, mode: model.mode, command: model.footerCommand,
        extensionCommand: model.mode == .extensionList || model.mode == .extensionImage
          ? model.extensionCommand
          : model.mode == .extensionCalendar
            // What its command answered for the days picked.
            ? model.extensionCommand.map { (model.selected?.title ?? $0.title, $0.icon) }
            : model.mode == .extensionForm
              ? model.extensionCommand.map { (model.extensionForm?.title ?? $0.title, $0.icon) }
              : nil,
        submitTitle: model.extensionForm?.submit ?? "Submit",
        pasteTarget: model.pasteTarget, onCommand: onCommand)
    }
    // A form dropdown's or a filter's open list, under it, in a window of its own so it can run
    // past the panel's edge, as Raycast's does.
    .overlayPreferenceValue(FormMenuAnchor.self) { anchor in
      if let menu = model.formMenu, let anchor {
        GeometryReader { proxy in
          let frame = proxy[anchor]
          ZStack(alignment: .topLeading) {
            Color.clear.contentShape(Rectangle()).onTapGesture { model.formMenu = nil }
            FloatingCard(
              placement: menu.trailing ? .belowTrailing : .below, overhang: DropdownCard.overhang
            ) {
              DropdownCard(
                menu: menu, width: menu.width ?? Metrics.formFieldWidth + DropdownCard.overhang * 2
              ) { model.formMenu?.point(at: $0) }
            }
            .frame(width: frame.width, height: frame.height)
            .offset(x: frame.minX, y: frame.minY)
            .allowsHitTesting(false)
          }
        }
      }
    }
    // An argument dropdown's open list, under the dropdown, over the rows.
    .overlayPreferenceValue(ArgumentAnchors.self) { anchors in
      if model.argumentMenu != nil, let index = model.argumentDropdown, let anchor = anchors[index]
      {
        GeometryReader { proxy in
          let frame = proxy[anchor]
          ZStack(alignment: .topLeading) {
            Color.clear.contentShape(Rectangle()).onTapGesture { onCommand(.closeArgumentMenu) }
            ArgumentMenuCard(model: model, onCommand: onCommand)
              // Under the dropdown, kept inside the panel when it sits near the edge.
              .offset(
                x: min(frame.minX, proxy.size.width - ArgumentMenuCard.width - 8),
                y: frame.maxY + 6)
          }
        }
      }
    }
    .overlay {
      if let menu = model.menu {
        ZStack(alignment: menu.isRoot ? .bottomLeading : .bottomTrailing) {
          // A click anywhere outside the card closes it, like a dialog's backdrop.
          Color.clear.contentShape(Rectangle()).onTapGesture { onCommand(.cancel) }
          MenuCard(
            menu: menu, pasteTarget: model.pasteTarget, pasteApp: model.pasteApp,
            onCommand: onCommand
          )
          // Covers the footer, as Raycast's action panel does.
          .padding(8)
        }
      }
    }
    .overlay {
      if let editor = model.configureEditor {
        ZStack(alignment: .bottomTrailing) {
          // Closes it, where Esc in Set Hotkey… goes back to the menu.
          Color.clear.contentShape(Rectangle()).onTapGesture { onCommand(.back) }
          ConfigureEditorCard(editor: editor, onCommand: onCommand).padding(8)
        }
      }
    }
    .overlay {
      if let confirmation = model.confirmation {
        ConfirmationCard(
          confirmation: confirmation, onCommand: onCommand)
      }
    }
  }

  private var argumentFieldsShown: Bool {
    model.argumentScript.flatMap { model.scriptArguments[$0] }?.isEmpty == false
  }

  /// What's typed, or the placeholder while nothing is, measured in the search field's font with
  /// room for the caret and no more, so the command's icon sits close as Raycast's does; at most
  /// 320 points, so a long query leaves the fields room.
  private var queryWidth: CGFloat {
    let font = NSFont.systemFont(ofSize: Metrics.queryFontSize)
    let shown = model.query.isEmpty ? model.mode.placeholder : model.query
    let width = (shown as NSString).size(withAttributes: [.font: font]).width
    return min(ceil(width) + 4, 320)
  }

  private var resultList: some View { resultList(isCovered: false) }

  private func resultList(isCovered: Bool) -> some View {
    ResultList(
      model: model, selectedID: selectedID, hotkeys: model.hotkeys,
      showsKind: model.mode == .root, settingsVersion: model.settingsVersion,
      startOverRequest: model.startOverRequest, isCovered: isCovered
    ) { onCommand(.activate($0)) }
  }
}

private struct EmptyState: View {
  let query: String
  let mode: LauncherMode
  var storeStatus = StoreStatus.ready
  /// The open extension's own words for a list with no rows, and one where nothing matches.
  var extensionTexts: ExtensionTexts = (nil, nil, nil, nil, false)
  var storeFilter: Store.Filter?

  /// An extension's list with no rows to match, rather than none that match: its command
  /// answered none, whatever is typed, or nothing is typed.
  private var isEmptyExtensionList: Bool {
    mode == .extensionList
      && (extensionTexts.isEmpty || query.trimmingCharacters(in: .whitespaces).isEmpty)
  }

  private var message: String {
    switch mode {
    case .root:
      "Nothing matches “\(query)”. Add a Quicklink in Settings to search the web with it."
    case .clipboard where query.trimmingCharacters(in: .whitespaces).isEmpty:
      "Text and images you copy show up here."
    case .clipboard:
      "Nothing copied contains “\(query)”."
    case .snippets where query.trimmingCharacters(in: .whitespaces).isEmpty:
      "Save text you type again and again with Create Snippet."
    case .snippets:
      "No snippet contains “\(query)”."
    case .snippetForm, .quicklinkForm, .extensionForm, .clipForm, .scriptOutput:
      ""
    case .scriptCommands where query.trimmingCharacters(in: .whitespaces).isEmpty:
      "Script Commands in the folders set under Settings › Script Commands show up here."
    case .scriptCommands:
      "No Script Command matches “\(query)”."
    case .quicklinks where query.trimmingCharacters(in: .whitespaces).isEmpty:
      "Make a link you open often, with a {query} for what's typed, with Create Quicklink."
    case .quicklinks:
      "No Quicklink matches “\(query)”."
    case .notes where query.trimmingCharacters(in: .whitespaces).isEmpty:
      "Notes you write with Create Note show up here."
    case .notes:
      "No note contains “\(query)”."
    case .runningApps:
      "No running app matches “\(query)”."
    case .files where query.trimmingCharacters(in: .whitespaces).isEmpty:
      "Files you open show up here."
    case .files:
      "No file in your home folder is named like “\(query)”."
    case .filesContent where query.trimmingCharacters(in: .whitespaces).isEmpty:
      "Type words to find the files in your home folder that hold them."
    case .filesContent:
      "No file in your home folder holds words starting with “\(query)”."
    case .extensionImage, .extensionCalendar:
      ""
    case .emoji:
      "No emoji or symbol matches “\(query)”."
    case .pick:
      "No line matches “\(query)”."
    case .extensionList where isEmptyExtensionList:
      extensionTexts.empty ?? "Nothing to show."
    case .extensionList:
      extensionTexts.noMatch?.replacing("{query}", with: query) ?? "Nothing matches “\(query)”."
    case .store:
      switch storeStatus {
      case .loading: "Loading the Store…"
      case .failed(let reason): "Couldn't load the Store: \(reason)"
      case .ready where query.trimmingCharacters(in: .whitespaces).isEmpty:
        storeFilter == .installed
          ? "Extensions you install show up here." : "The Store lists no extensions yet."
      case .ready: "No extension matches “\(query)”."
      }
    case .storeDetail: ""
    }
  }

  var body: some View {
    VStack(spacing: 10) {
      // The Store being fetched isn't an empty one: a spinner, and no "No Results" over it.
      if mode == .store, storeStatus == .loading {
        ProgressView().controlSize(.small)
      } else {
        Glyph("magnifyingglass", pointSize: 34)
          .foregroundStyle(.tertiary)
        // Search in Files lists nothing until a word is typed: that's no failed search. Nor is
        // an extension's list with no rows, when it has its own heading for that.
        Text(
          mode == .filesContent && query.trimmingCharacters(in: .whitespaces).isEmpty
            ? "Search in Files"
            : (isEmptyExtensionList ? extensionTexts.emptyTitle : nil) ?? "No Results"
        )
        .font(.system(size: Metrics.emptyTitleFontSize, weight: .semibold))
      }
      Text(message)
        .font(.system(size: Metrics.emptyMessageFontSize))
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
        .frame(maxWidth: 360)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

/// A calculation as Raycast shows it: the expression and the answer large, an arrow between
/// them, what the calculation is under the one and the answer in words under the other.
struct CalculatorCard: View {
  let result: SearchResult
  let isSelected: Bool

  var body: some View {
    HStack(spacing: 0) {
      side(expression, tag: result.tags.first ?? Calculator.operation(result.subtitle))
      VStack(spacing: 10) {
        Rectangle().fill(.quaternary).frame(width: 1)
        Glyph("arrow.right", pointSize: 15)
        if let updated = result.accessory {
          // Wider than the column, which it spills over rather than widen.
          Text(updated)
            .font(.system(size: Metrics.rowKindFontSize))
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .fixedSize()
            .frame(width: 1)
            .padding(.top, -6)
        }
        Rectangle().fill(.quaternary).frame(width: 1)
      }
      side(Text(result.title), tag: result.tags.last ?? Double(result.title).map(Calculator.words))
    }
    .frame(height: 124)
    .background(
      RoundedRectangle(cornerRadius: 12)
        .fill(Color.primary.opacity(isSelected ? 0.12 : 0.06))
    )
    .contentShape(Rectangle())
  }

  /// The expression as typed, its operators dimmed as Raycast's.
  private var expression: Text {
    result.subtitle.reduce(Text("")) { text, character in
      let part = Text(String(character))
      return text + ("+-*/%^×÷()".contains(character) ? part.foregroundStyle(.secondary) : part)
    }
  }

  /// The value centered 50pt down the card and its tag 102pt, as Raycast places them.
  private func side(_ value: Text, tag: String?) -> some View {
    VStack(spacing: 0) {
      value
        .font(.system(size: 26, weight: .semibold))
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .frame(height: 32)
        .padding(.top, 34)
      if let tag {
        Text(tag)
          .font(.system(size: Metrics.rowKindFontSize))
          .lineLimit(1)
          .padding(.horizontal, 8)
          .frame(height: 20)
          .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
          .padding(.top, 26)
      }
      Spacer(minLength: 0)
    }
    .padding(.horizontal, 16)
    .frame(maxWidth: .infinity)
  }
}

/// App icons as macOS draws them; everything else as a white symbol on a colored tile.
struct ResultIcon: View {
  let result: SearchResult

  var body: some View {
    if let favicon = result.favicon {
      // An extension's row that asked for its page's, as a bookmark's.
      LinkIcon(url: favicon) { symbol }
    } else {
      symbol
    }
  }

  private static func dotColor(_ name: String) -> Color {
    switch name {
    case "blue": .blue
    case "green": .green
    case "yellow": .yellow
    case "orange": .orange
    case "red": .red
    case "purple": .purple
    case "pink": .pink
    default: .gray
    }
  }

  /// A color itself as a row's icon, from its `#RRGGBB`.
  private static func swatch(_ hex: String) -> some View {
    RoundedRectangle(cornerRadius: 6)
      .fill(Color(hex: hex))
      .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.primary.opacity(0.15)))
      .frame(width: 24, height: 24)
  }

  @ViewBuilder private var symbol: some View {
    switch result.action {
    case _ where result.swatch != nil:
      // An extension's row of a color: the color itself.
      Self.swatch(result.swatch ?? "")
    case _ where result.dot != nil:
      // The row's own mark, as Raycast's HTTP Status Codes colors each code's dot by its class.
      Circle().fill(Self.dotColor(result.dot ?? "")).frame(width: 10, height: 10)
        .frame(width: 24, height: 24)
    case _ where result.kind == .extensionItem && Tabler.names[result.symbol ?? ""] != nil:
      // The row's own glyph, by its name in the icon table, as Clean Keyboard's durations tell
      // seconds from minutes; a name the table doesn't have leaves the extension's icon.
      tile(result.symbol ?? "", .gray)
    case .stopBackground where Tabler.symbol(result.symbol ?? "") != nil:
      // What a background command's status names.
      tile(Tabler.symbol(result.symbol ?? "") ?? "", .gray)
    case _ where result.kind == .extensionItem || result.kind == .storeExtension, .openExtension,
      .extensionAlternate, .extensionRun, .startBackground, .stopBackground, .store,
      .discardFormDraft:
      // The extension's own icon, as Raycast draws an extension's on its commands and rows.
      if let url = result.thumbnail, let icon = ExtensionIconImage(url: url, size: 24) {
        icon
      } else {
        tile("square.grid.2x2.fill", .gray)
      }
    case _ where result.kind == .note:
      IconTile(art: BuiltinCommand.ripcordNotes.art)
    case .openWith(let url, let app) where !url.isFileURL:
      // A page, by the browser it opens in: favicons would send the history to a server.
      Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable()
        .frame(width: 30, height: 30)
        .padding(-3)
    case .openWith:
      tile("arrow.up.forward.app", .gray)
    case .open(let url) where url.isFileURL:
      // App icons carry a transparent margin, so draw them larger than the 24pt slot to match.
      Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable()
        .frame(width: 30, height: 30)
        .padding(-3)
    case .copy:
      tile("plus.forwardslash.minus", .orange)
    case .searchFiles:
      IconTile(art: BuiltinCommand.searchFiles.art)
    case .searchSnippets:
      IconTile(art: BuiltinCommand.searchSnippets.art)
    case .pick:
      tile("list.bullet", .gray)
    case .open(let url) where result.kind == .quicklink:
      LinkIcon(url: url) { tile("link", .purple) }
    case .open:
      tile("link", .purple)
    case .run(let command):
      IconTile(art: command.art, badge: command.badge)
    case .system(let action, _):
      IconTile(art: action.art, badge: action.badge)
    case .window(let layout):
      IconTile(art: layout.art, badge: layout.badge)
    case .reveal:
      tile("folder", .gray)
    case .showInfo:
      tile("info.circle", .gray)
    case .pasteText, .setQuery:
      tile("plus.forwardslash.minus", .orange)
    case .setVolume:
      tile("speaker.wave.3.fill", .gray)
    case .deleteQuicklink, .deleteAllQuicklinks:
      tile("trash", .gray)
    case .editQuicklink, .duplicateQuicklink:
      tile("pencil", .gray)
    case .toggleFavorite, .moveFavorite:
      tile("star", .yellow)
    case .runScript:
      if let emoji = result.symbol {
        Text(emoji).font(.system(size: Metrics.iconEmojiFontSize)).frame(width: 24, height: 24)
      } else {
        tile("terminal", .gray)
      }
    case .openDraft(.snippet), .discardDraft(.snippet):
      let command = BuiltinCommand.createSnippet
      IconTile(art: command.art, badge: command.badge)
    case .emoji, .emojiSkinToneMenu, .togglePinnedEmoji, .resetEmojiRanking:
      tile(BuiltinCommand.searchEmoji.symbol, BuiltinCommand.searchEmoji.color)
    case .openNote, .deleteNote, .copyNoteAsMenu, .duplicateNote, .deleteAllNotes:
      IconTile(art: BuiltinCommand.ripcordNotes.art)
    case .submenu:
      tile("doc.on.doc", .gray)
    case .saveAsSnippet:
      IconTile(art: BuiltinCommand.createSnippet.art, badge: BuiltinCommand.createSnippet.badge)
    case .configure, .configureMenu, .setHotkey, .setAlias, .deleteHotkey, .deleteAlias,
      .disableCommand, .controlApp, .resetRanking:
      tile("gearshape", .gray)
    case .snippet:
      // Plain, as Raycast draws a snippet's icon.
      Glyph(result.symbol ?? "doc", pointSize: 15)
        .foregroundStyle(.secondary)
        .frame(width: 24, height: 24)
    case .clip where result.kind == .file:
      // The file's own icon, as Finder shows it.
      if let path = result.thumbnail?.path {
        Image(nsImage: NSWorkspace.shared.icon(forFile: path))
          .resizable()
          .frame(width: 24, height: 24)
      }
    case .clip where result.kind == .text && ClipType.isLink(result.title):
      LinkIcon(url: URL(string: result.title.trimmingCharacters(in: .whitespaces))) {
        tile("doc.text", .gray)
      }
    case .clip:
      if let thumbnail = result.thumbnail {
        // Cropped to a rounded square, as Raycast draws them.
        Thumbnail(url: thumbnail, maxPixelSize: 64, fill: true)
          .frame(width: 24, height: 24)
          .clipShape(RoundedRectangle(cornerRadius: 5))
      } else {
        tile("doc.text", .gray)
      }
    }
  }

  private func tile(_ symbol: String, _ color: Color) -> some View {
    Glyph(symbol, pointSize: 12)
      .foregroundStyle(.white)
      .frame(width: 24, height: 24)
      .background(color.gradient, in: RoundedRectangle(cornerRadius: 6))
  }
}

extension WindowLayout {
  /// Its icon: the screen with the window on it, or for a move or resize a glyph on the tile.
  var art: IconTile.Art { iconParts.isEmpty ? .glyph(symbol, .indigo) : .layout(self) }

  /// Which way a display move goes.
  var badge: IconTile.Badge? {
    switch self {
    case .nextDisplay: IconTile.Badge(symbol: "arrow.right")
    case .previousDisplay: IconTile.Badge(symbol: "arrow.left")
    default: nil
    }
  }

  /// The glyph for a move or resize, a white symbol on an indigo tile.
  fileprivate var symbol: String {
    switch self {
    case .leftHalf: "rectangle.lefthalf.filled"
    case .rightHalf: "rectangle.righthalf.filled"
    case .topHalf: "rectangle.tophalf.filled"
    case .bottomHalf: "rectangle.bottomhalf.filled"
    case .topLeftQuarter: "rectangle.inset.topleft.filled"
    case .topRightQuarter: "rectangle.inset.topright.filled"
    case .bottomLeftQuarter: "rectangle.inset.bottomleft.filled"
    case .bottomRightQuarter: "rectangle.inset.bottomright.filled"
    case .firstThird, .centerThird, .lastThird: "rectangle.split.3x1"
    case .firstTwoThirds, .lastTwoThirds: "rectangle.split.2x1"
    case .firstFourth, .secondFourth, .thirdFourth, .lastFourth, .firstThreeFourths,
      .lastThreeFourths:
      "rectangle.split.3x1"
    case .topThird, .topTwoThirds: "rectangle.tophalf.filled"
    case .bottomThird, .bottomTwoThirds: "rectangle.bottomhalf.filled"
    case .middleThird, .centerHalf, .centerTwoThirds, .centerThreeFourths:
      "rectangle.center.inset.filled"
    case .maximizeHeight, .maximizeWidth: "arrow.up.left.and.arrow.down.right"
    case .reasonableSize: "rectangle.inset.filled"
    case .makeLarger: "arrow.up.left.and.arrow.down.right"
    case .toggleFullscreen: "viewfinder"
    case .makeSmaller: "arrow.down.right.and.arrow.up.left"
    case .moveTop: "arrow.up.to.line"
    case .moveBottom: "arrow.down.to.line"
    case .moveLeft: "arrow.left.to.line"
    case .moveRight: "arrow.right.to.line"
    case .minimize: "dock.arrow.down.rectangle"
    case .maximize: "arrow.up.left.and.arrow.down.right"
    case .almostMaximize: "rectangle.inset.filled"
    case .center: "rectangle.center.inset.filled"
    case .nextDisplay, .previousDisplay: "display"
    case .restore: "arrow.uturn.backward"
    }
  }
}

extension SystemAction {
  /// Its icon, a white SF Symbol on a gray tile, as Raycast draws System Actions.
  fileprivate var symbol: String {
    switch self {
    case .lockScreen: "lock.fill"
    case .logOut: "rectangle.portrait.and.arrow.right"
    case .restart: "restart"
    case .shutDown: "power"
    case .sleep: "moon.fill"
    case .sleepDisplays: "display"
    case .showScreenSaver: "sparkles"
    case .playPause: "playpause.fill"
    case .nextTrack: "forward.fill"
    case .previousTrack: "backward.fill"
    case .toggleMute: "speaker.slash.fill"
    case .volumeUp: "speaker.wave.3.fill"
    case .volumeDown: "speaker.wave.1.fill"
    case .setVolume, .setVolume25, .setVolume50, .setVolume75, .setVolume100: "speaker.wave.3.fill"
    case .setVolume0: "speaker.slash.fill"
    case .hideOtherApps: "eye.slash.fill"
    case .unhideAllApps: "eye.fill"
    case .quitAllApps, .quitOtherApps: "xmark.app.fill"
    case .restartFrontmostApp: "arrow.clockwise"
    case .openTrash: "trash"
    case .emptyTrash: "trash.fill"
    case .ejectAllDisks: "eject.fill"
    case .showDesktop: "photo.artframe"
    case .toggleAppearance: "circle.lefthalf.filled"
    case .toggleHiddenFiles: "eye.trianglebadge.exclamationmark"
    }
  }
}

extension BuiltinCommand {
  /// Its icon: a white SF Symbol on a tile of this color.
  fileprivate var symbol: String {
    switch self {
    case .clipboardHistory: "list.clipboard.fill"
    case .searchSnippets: "doc.plaintext.fill"
    case .createSnippet: "doc.badge.plus"
    case .exportSnippets: "square.and.arrow.up"
    case .importSnippets: "square.and.arrow.down"
    case .settings: "gearshape.fill"
    case .store: "bag"
    case .createQuicklink: "link"
    case .searchQuicklinks: "link"
    case .exportQuicklinks: "square.and.arrow.up"
    case .importQuicklinks: "square.and.arrow.down"
    case .searchEmoji: "face.smiling"
    case .searchScriptCommands: "terminal"
    case .ripcordNotes, .searchNotes: "note.text"
    case .runningApplications: "square.grid.2x2.fill"
    case .searchFiles: "doc.text.magnifyingglass"
    case .createNote: "doc.badge.plus"
    case .resetWindowPosition: "macwindow"
    case .checkForUpdates: "arrow.clockwise"
    case .quit: "power"
    }
  }

  fileprivate var color: Color {
    switch self {
    case .clipboardHistory, .quit: .red
    case .searchSnippets, .createSnippet, .exportSnippets, .importSnippets: .blue
    // Raycast's Quicklinks purple, apart from Snippets' blue.
    case .createQuicklink, .searchQuicklinks, .importQuicklinks, .exportQuicklinks: .purple
    case .searchEmoji: .orange
    case .searchScriptCommands: .gray
    case .ripcordNotes, .createNote, .searchNotes: .orange
    case .runningApplications: .blue
    case .searchFiles: .gray
    case .settings, .resetWindowPosition, .checkForUpdates: .gray
    case .store: .red
    }
  }
}

extension BuiltinCommand {
  /// Its icon: the picture the icon review gave it, or its symbol on its tile.
  var art: IconTile.Art {
    switch self {
    case .clipboardHistory: .picture("clipboard-history")
    case .searchSnippets, .createSnippet, .exportSnippets, .importSnippets: .picture("snippets")
    case .ripcordNotes, .searchNotes, .createNote: .picture("notes")
    case .runningApplications: .picture("applications")
    case .resetWindowPosition: .picture("window")
    // Ripcord's own, as Raycast shows its logo on its settings.
    case .settings: .image(NSApp.applicationIconImage)
    default: .glyph(symbol, color)
    }
  }

  /// What sets it apart from the others drawn alike: create, export, import, search or remove.
  var badge: IconTile.Badge? {
    switch self {
    case .createSnippet, .createQuicklink, .createNote: IconTile.Badge(symbol: "plus")
    case .exportSnippets, .exportQuicklinks: IconTile.Badge(symbol: "arrow.up")
    case .importSnippets, .importQuicklinks: IconTile.Badge(symbol: "arrow.down")
    case .searchNotes, .searchScriptCommands: IconTile.Badge(symbol: "magnifyingglass")
    default: nil
    }
  }
}

extension SystemAction {
  var art: IconTile.Art {
    switch self {
    case .unhideAllApps, .quitAllApps, .quitOtherApps, .restartFrontmostApp: .picture("window")
    case .toggleHiddenFiles: .picture("hidden-files")
    default: .glyph(symbol, .gray)
    }
  }

  var badge: IconTile.Badge? {
    switch self {
    case .sleepDisplays: IconTile.Badge(symbol: "moon")
    // The review kept the speaker and asked for these badges, as Raycast draws them.
    case .volumeUp: IconTile.Badge(symbol: "plus")
    case .volumeDown: IconTile.Badge(symbol: "minus")
    case .unhideAllApps: IconTile.Badge(symbol: "eye.fill")
    case .quitAllApps, .quitOtherApps: .red("xmark")
    case .restartFrontmostApp: .red("arrow.clockwise")
    default: nil
    }
  }
}

/// The selected clip in full, then its details, as Raycast's Clipboard History shows them.
private struct ClipPreview: View {
  let item: ClipItem
  let imageURL: URL?
  // Worked out when the preview is built rather than in body, which redraws more often.
  private let details: [(label: String, value: String)]
  private let sourceApp: URL?

  init(item: ClipItem, imageURL: URL?) {
    self.item = item
    self.imageURL = imageURL
    let content: [(label: String, value: String)] =
      switch item.content {
      case .text(let text):
        [
          ("Type", "Text"), ("Characters", "\(text.count)"),
          ("Words", "\(text.split(whereSeparator: \.isWhitespace).count)"),
        ]
      case .image(_, let width, let height):
        [("Type", "Image"), ("Dimensions", "\(width)×\(height)")]
          + (item.size.map { [("Size", Int64($0).formatted(.byteCount(style: .file)))] } ?? [])
      case .files(let paths):
        [("Type", paths.count == 1 ? "File" : "\(paths.count) Files")]
          // The kind Finder's Get Info gives, for one file.
          + (paths.count == 1
            ? (try? URL(fileURLWithPath: paths[0]).resourceValues(forKeys: [
              .localizedTypeDescriptionKey
            ]).localizedTypeDescription).map { [("Kind", $0)] } ?? [] : [])
          + (item.size.map { [("Size", Int64($0).formatted(.byteCount(style: .file)))] } ?? [])
          + paths.prefix(20).map { ("Path", ($0 as NSString).abbreviatingWithTildeInPath) }
      }
    details =
      content + [
        ("Times copied", "\(item.copies)"),
        ("Last copied", Self.copiedAt(item.date)),
        ("First copied", Self.copiedAt(item.firstDate)),
      ]
    sourceApp = item.source.flatMap {
      NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)
    }
  }

  /// "Today at 9:39", as Raycast writes it; a full date further back.
  private static func copiedAt(_ date: Date) -> String {
    let time = date.formatted(date: .omitted, time: .shortened)
    if Calendar.current.isDateInToday(date) { return "Today at \(time)" }
    if Calendar.current.isDateInYesterday(date) { return "Yesterday at \(time)" }
    return date.formatted(date: .abbreviated, time: .shortened)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Group {
        switch item.content {
        case .text(let text):
          ScrollView {
            // A link's social image over it, as Raycast shows a copied link.
            if ClipType.isLink(text),
              let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              let image = LinkPreviews.shared.image(for: url)
            {
              Thumbnail(url: image, maxPixelSize: 800, cornerRadius: 10)
                .frame(maxWidth: .infinity, maxHeight: 180)
                .padding([.horizontal, .top], 16)
            }
            // A 1 MB clip would stall layout; the start is what anyone reads here.
            Text(String(text.prefix(20_000)))
              .font(.system(size: Metrics.previewFontSize))
              .textSelection(.enabled)
              .frame(maxWidth: .infinity, alignment: .topLeading)
              .padding(16)
          }
          .thinScroller()
        case .image:
          if let imageURL {
            Thumbnail(url: imageURL, maxPixelSize: 800, cornerRadius: 10)
              .padding(16)
              .frame(maxWidth: .infinity, maxHeight: .infinity)
          }
        case .files(let paths):
          // The first file's icon, large, as Raycast previews a copied file.
          Image(nsImage: NSWorkspace.shared.icon(forFile: paths.first ?? "/"))
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: 128, height: 128)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
      }
      // A fixed share for the clip; the details scroll under the footer, as in Raycast.
      .frame(height: 210)
      Divider().opacity(0.5)
      Information {
        if let sourceApp {
          detailRow("Source", index: 0) {
            HStack(spacing: 6) {
              Image(nsImage: NSWorkspace.shared.icon(forFile: sourceApp.path)).resizable()
                .frame(width: 16, height: 16)
              Text(FileManager.default.displayName(atPath: sourceApp.path))
            }
          }
        }
        ForEach(Array(details.enumerated()), id: \.offset) { index, row in
          detailRow(row.label, index: index + (sourceApp == nil ? 0 : 1)) { Text(row.value) }
        }
      }
    }
  }
}

/// Create Snippet's form, as Raycast lays it out: the text on the left, name and keyword on the
/// right. ⌘↵ saves; Return types a new line.
private struct SnippetForm: View {
  @Bindable var model: LauncherModel
  @FocusState private var focus: Field?

  enum Field: CaseIterable { case text, name, keyword, tags }
  /// The snippet's caret or selection, kept while another field has focus, so a placeholder
  /// chip goes where the caret last was.
  @State private var selection: TextSelection?
  @State private var highlighter = PlaceholderHighlighter()

  var body: some View {
    HStack(alignment: .top, spacing: 28) {
      VStack(alignment: .leading, spacing: 8) {
        label("Snippet")
        TextEditor(text: $model.draft.text, selection: $selection)
          .font(.system(size: Metrics.formTextBoxFontSize))
          .scrollContentBackground(.hidden)
          .scrollIndicators(.never)
          .padding(10)
          // Down to the footer, level with the placeholders at the bottom of the right column.
          .frame(maxHeight: .infinity)
          .field(isFocused: focus == .text)
          .focused($focus, equals: .text)
          .tabs(from: .text, focus: $focus)
      }
      VStack(alignment: .leading, spacing: 8) {
        label("Name & Icon")
        HStack(spacing: 0) {
          TextField("Snippet name", text: $model.draft.name)
            .focused($focus, equals: .name)
            .tabs(from: .name, focus: $focus)
            .textFieldStyle(.plain)
            .textInput()
            .padding(.horizontal, Metrics.formFieldPadding)
          Divider().frame(height: 20)
          Button {
            model.isPickingIcon.toggle()
          } label: {
            HStack(spacing: 6) {
              Glyph(model.draft.icon ?? "doc", pointSize: 14)
              Glyph(model.isPickingIcon ? "chevron.up" : "chevron.down", pointSize: 10)
            }
            .padding(.horizontal, Metrics.formFieldPadding)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityLabel("Choose an icon")
        }
        .frame(height: Metrics.formFieldHeight)
        .field(isFocused: focus == .name)
        // Raycast's picker drops down from the field, over what's below it.
        .overlay(alignment: .topTrailing) {
          if model.isPickingIcon {
            IconPicker(selection: $model.draft.icon) { model.isPickingIcon = false }
              .offset(y: 44)
          }
        }
        .zIndex(1)
        label("Keyword").padding(.top, 14)
        TextField(
          "Keyword",
          text: Binding {
            model.draft.keyword ?? ""
          } set: {
            model.draft.keyword = $0.isEmpty ? nil : $0
          }
        )
        .focused($focus, equals: .keyword)
        .tabs(from: .keyword, focus: $focus)
        .inputField(isFocused: focus == .keyword)
        label("Tags").padding(.top, 14)
        TextField("Tags, separated by commas", text: $model.tagsText)
          .focused($focus, equals: .tags)
          .tabs(from: .tags, focus: $focus)
          .inputField(isFocused: focus == .tags)
        Spacer(minLength: 16)
        PlaceholderList { insert($0) }
      }
      .frame(width: 280)
    }
    .font(.system(size: Metrics.formFontSize))
    .padding(.horizontal, 40)
    .padding(.top, 4)
    // Clear of the floating footer, with the same gap the sides have.
    .padding(.bottom, LauncherController.footerHeight + 12)
    .frame(maxHeight: .infinity, alignment: .top)
    // On the next pass: as the form appears, the search field it replaces is still first
    // responder, and a panel opened straight into the form isn't key yet.
    .onAppear {
      DispatchQueue.main.async {
        focus = .text
        highlighter.attach()
      }
    }
    // Back to the name once the icon list closes, however it closed.
    .onChange(of: model.isPickingIcon) { if !model.isPickingIcon { focus = .name } }
  }

  /// Replaces the selection (or puts at the caret, or at the end with no caret yet) with
  /// `token`, and leaves the caret after it in the focused text box.
  private func insert(_ token: String) {
    let text = model.draft.text
    let range: Range<String.Index> =
      if case .selection(let range)? = selection?.indices, range.upperBound <= text.endIndex {
        range
      } else {
        text.endIndex..<text.endIndex
      }
    let caret = text.distance(from: text.startIndex, to: range.lowerBound) + token.count
    let filled = String(text[..<range.lowerBound]) + token + String(text[range.upperBound...])
    model.draft.text = filled
    selection = TextSelection(insertionPoint: filled.index(filled.startIndex, offsetBy: caret))
    focus = .text
  }

  private func label(_ text: String) -> some View {
    Text(text).font(.system(size: Metrics.formLabelFontSize)).foregroundStyle(.secondary)
  }
}

/// Create Quicklink's form, as Raycast's lays it out: the link first, then its name, labels on
/// the right of their column and every field the same width. ⌘↵ saves.
private struct QuicklinkForm: View {
  @Bindable var model: LauncherModel
  @FocusState private var focus: Field?

  enum Field: CaseIterable { case link, name, keyword }

  var body: some View {
    formGrid {
      GridRow {
        formLabel("Link")
        TextField("https://www.google.com/search?q={query}", text: $model.quicklinkDraft.link)
          .autocorrectionDisabled()
          .focused($focus, equals: .link)
          .tabs(from: .link, focus: $focus, among: Field.allCases)
          .inputField(isFocused: focus == .link)
          .frame(width: Metrics.formFieldWidth)
      }
      GridRow {
        Color.clear.frame(width: 1, height: 1)
        Text("Include {query} for what's typed after its name or keyword.")
          .font(.system(size: Metrics.formLabelFontSize))
          .foregroundStyle(.secondary)
          .frame(width: Metrics.formFieldWidth, alignment: .leading)
      }
      GridRow {
        formLabel("Name")
        TextField("Quicklink name", text: $model.quicklinkDraft.name)
          .focused($focus, equals: .name)
          .tabs(from: .name, focus: $focus, among: Field.allCases)
          .inputField(isFocused: focus == .name)
          .frame(width: Metrics.formFieldWidth)
      }
      GridRow {
        formLabel("Keyword")
        TextField("Optional, as g for Google", text: $model.quicklinkDraft.keyword)
          .autocorrectionDisabled()
          .focused($focus, equals: .keyword)
          .tabs(from: .keyword, focus: $focus, among: Field.allCases)
          .inputField(isFocused: focus == .keyword)
          .frame(width: Metrics.formFieldWidth)
      }
    }
    // On the next pass: the search field it replaces is still first responder as it appears.
    .onAppear { DispatchQueue.main.async { focus = .link } }
  }
}

/// Clipboard History's Edit, as Raycast's: the entry's text in one box.
private struct ClipEditForm: View {
  @Bindable var model: LauncherModel
  @FocusState private var isFocused: Bool

  var body: some View {
    formGrid {
      // The label beside the box's first line, as an extension form's text box has it.
      GridRow(alignment: .top) {
        formLabel("Content").frame(height: Metrics.formFieldHeight)
        TextEditor(text: $model.clipText)
          .scrollContentBackground(.hidden)
          .scrollIndicators(.never)
          .padding(10)
          .frame(width: Metrics.formFieldWidth, height: Metrics.formTextAreaHeight)
          .field(isFocused: isFocused)
          .focused($isFocused)
      }
    }
    // On the next pass: the search field it replaces is still first responder as it appears.
    .onAppear {
      DispatchQueue.main.async {
        isFocused = true
        // Kept as typed: a command or password fixed here mustn't gain curly quotes or dashes.
        guard let content = launcherPanel()?.contentView,
          let textView = snippetTextView(in: content)
        else { return }
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
      }
    }
  }
}

/// A form of one column, as Raycast lays one out: its rows under the header, clear of the
/// floating footer.
@MainActor private func formGrid(@ViewBuilder rows: () -> some View) -> some View {
  Grid(alignment: .leading, horizontalSpacing: formLabelSpacing, verticalSpacing: 18, content: rows)
    .font(.system(size: Metrics.formFontSize))
    // As much room right of the fields as the labels take left of them, so the fields sit in
    // the panel's middle with the labels hung beside, as Raycast's forms do.
    .padding(.trailing, formLabelWidth + formLabelSpacing)
    .padding(.top, 28)
    // Clear of the floating footer.
    .padding(.bottom, LauncherController.footerHeight + 12)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
}

/// A field's label in a form of one column, on the right of its column. A function, as the
/// separator is, so the grid lays out the very views the forms had of their own.
@MainActor private func formLabel(_ text: String) -> some View {
  Text(text).font(.system(size: Metrics.formLabelFontSize)).foregroundStyle(.secondary)
    .frame(width: formLabelWidth, alignment: .trailing)
    .gridColumnAlignment(.trailing)
}

/// The label column's width, the same in every form, and its gap to the fields.
private let formLabelWidth: CGFloat = 120
private let formLabelSpacing: CGFloat = 20

/// The line across such a form.
@MainActor private func formSeparator() -> some View {
  // Across the panel, not the grid, which is set left of its middle.
  Color.clear.frame(height: 9).gridCellColumns(2)
    .overlay {
      Divider().opacity(0.5).frame(width: LauncherController.size.width - 28)
        .offset(x: (formLabelWidth + formLabelSpacing) / 2)
    }
}

/// A form's dropdown, as Raycast's: a field of the same width with the choice on the left and a
/// chevron on the right, which Tab reaches. Space, Return, an arrow, a letter or a click opens
/// its list, drawn over the form by `DropdownCard`.
private struct FormDropdown: View {
  let model: LauncherModel
  let id: String
  let title: String
  let choices: [FormMenu.Choice]
  let selected: String
  let isFocused: Bool
  let onFocus: () -> Void
  let onPick: (String) -> Void

  private var isOpen: Bool { model.formMenu?.id == id }

  var body: some View {
    HStack {
      Text(title).lineLimit(1)
      Spacer(minLength: 8)
      Glyph(isOpen ? "chevron.up" : "chevron.down", pointSize: 11)
        .foregroundStyle(.secondary)
    }
    .padding(.horizontal, Metrics.formFieldPadding)
    .frame(width: Metrics.formFieldWidth, height: Metrics.formFieldHeight)
    .contentShape(Rectangle())
    .onTapGesture {
      onFocus()
      if isOpen { model.formMenu = nil } else { open() }
    }
    .field(isFocused: isFocused || isOpen)
    .anchorPreference(key: FormMenuAnchor.self, value: .bounds) { isOpen ? $0 : nil }
    // Takes the keys whatever the system's keyboard navigation setting says, as a field does.
    .focusable(true, interactions: .edit)
    .focusEffectDisabled()
    .onKeyPress(phases: [.down, .repeat]) { press in key(press) }
    .onChange(of: isFocused) { _, focused in
      if !focused, isOpen { model.formMenu = nil }
    }
    .accessibilityElement()
    .accessibilityLabel(title)
    .accessibilityAddTraits(.isButton)
  }

  private func open(filter: String = "") {
    var menu = FormMenu(id: id, choices: choices, filter: filter) { value in
      model.formMenu = nil
      onPick(value)
    }
    menu.highlight = filter.isEmpty ? choices.firstIndex { $0.value == selected } ?? 0 : 0
    model.formMenu = menu
  }

  private func key(_ press: KeyPress) -> KeyPress.Result {
    // ⌘ and ⌃ keys stay the form's, as ⌘↵ saves.
    guard press.modifiers.isDisjoint(with: [.command, .control]) else { return .ignored }
    let printable =
      !press.characters.isEmpty
      && press.characters.unicodeScalars.allSatisfy {
        !CharacterSet.controlCharacters.contains($0) && !(0xF700...0xF8FF).contains($0.value)
      }
    guard let menu = model.formMenu, isOpen else {
      switch press.key {
      case .space, .return, .downArrow, .upArrow: open()
      default:
        guard printable else { return .ignored }
        open(filter: press.characters)
      }
      return .handled
    }
    switch press.key {
    case .upArrow: model.formMenu?.highlight = max(menu.highlight - 1, 0)
    case .downArrow:
      model.formMenu?.highlight = min(menu.highlight + 1, max(menu.shown.count - 1, 0))
    case .return:
      guard menu.shown.indices.contains(menu.highlight) else { return .handled }
      menu.pick(menu.shown[menu.highlight].value)
    case .escape: model.formMenu = nil
    case .tab, KeyEquivalent("\u{19}"):
      // Closed, and on to the next field.
      model.formMenu = nil
      return .ignored
    // The Delete key arrives as U+007F, which `.delete` (U+0008) isn't.
    case .delete, .deleteForward, KeyEquivalent("\u{7F}"):
      model.formMenu?.filter = String(menu.filter.dropLast())
      model.formMenu?.highlight = 0
    default:
      guard printable else { return .handled }
      model.formMenu?.filter = menu.filter + press.characters
      model.formMenu?.highlight = 0
    }
    return .handled
  }
}

/// Where the form dropdown whose list is open sits, for the list to be drawn under it.
private struct FormMenuAnchor: PreferenceKey {
  static let defaultValue: Anchor<CGRect>? = nil
  static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
    value = nextValue() ?? value
  }
}

/// Shows a card in a child window beside the view it's laid over: the panel clips what it
/// draws, and a dropdown's list low in a form, or a tip over the search bar, doesn't fit inside.
private struct FloatingCard<Card: View>: NSViewRepresentable {
  enum Placement {
    /// Under the view, `overhang` wider on each side.
    case below
    /// Under the view, their right edges `overhang` apart.
    case belowTrailing
    /// Over the view, their right edges together.
    case aboveTrailing
  }

  var placement = Placement.below
  var overhang: CGFloat = 0
  @ViewBuilder let card: Card

  final class Coordinator {
    var window: NSPanel?
    /// One view for as long as the card is shown, so a list scrolls on from where it was.
    var host: NSHostingView<AnyView>?
  }

  func makeCoordinator() -> Coordinator { Coordinator() }
  func makeNSView(context: Context) -> NSView { NSView() }

  func updateNSView(_ view: NSView, context: Context) {
    // On the next pass: the view has no window or place yet as it's made.
    DispatchQueue.main.async {
      guard let parent = view.window else { return }
      let panel = context.coordinator.window ?? Self.makePanel()
      // Room around the card for its shadow, which the window's own would draw square.
      let margin = Self.shadowMargin
      let card = AnyView(
        card
          .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
          .padding(margin))
      let host = context.coordinator.host ?? NSHostingView(rootView: card)
      host.rootView = card
      if context.coordinator.host == nil {
        panel.contentView = host
        context.coordinator.host = host
      }
      let size = host.fittingSize
      let field = parent.convertToScreen(view.convert(view.bounds, to: nil))
      let origin: NSPoint
      switch placement {
      case .below:
        origin = NSPoint(
          x: field.minX - margin - overhang, y: field.minY - 8 - size.height + margin)
      case .belowTrailing:
        origin = NSPoint(
          x: field.maxX + overhang + margin - size.width, y: field.minY - 8 - size.height + margin)
      case .aboveTrailing:
        origin = NSPoint(x: field.maxX + margin - size.width, y: field.maxY + 6 - margin)
      }
      panel.setFrame(NSRect(origin: origin, size: size), display: true)
      if context.coordinator.window == nil {
        parent.addChildWindow(panel, ordered: .above)
        context.coordinator.window = panel
      }
    }
  }

  static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
    guard let panel = coordinator.window else { return }
    panel.parent?.removeChildWindow(panel)
    panel.orderOut(nil)
    coordinator.window = nil
    coordinator.host = nil
  }

  private static var shadowMargin: CGFloat { 24 }

  /// Never key: the keys stay with the panel, which would close on losing them.
  private static func makePanel() -> NSPanel {
    let panel = NSPanel(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    // The pointer over its rows counts though it's never key.
    panel.acceptsMouseMovedEvents = true
    return panel
  }
}

extension View {
  /// A card's ground where it floats past the panel's edge. Not glass or a material: there it's
  /// over whatever is on screen, which shows through them. Raycast's is opaque.
  fileprivate func floatingCard(radius: CGFloat = Metrics.cardRadius) -> some View {
    background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: radius))
      .overlay(
        RoundedRectangle(cornerRadius: radius)
          .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
  }
}

/// Every dropdown's open list, as Raycast's: a search line on top and the choices, filtered by
/// what's typed, one lit under the keys or the pointer. A form's dropdown, a Script Command's
/// argument and a list's filter all draw this one.
private struct DropdownCard: View {
  /// What's typed, and what the search line says before anything is.
  let filter: String
  var placeholder = "Search…"
  /// The choices the filter leaves.
  let rows: [FormMenu.Choice]
  let highlight: Int
  /// Whether the pointer lit the row: the list follows the keys only.
  var byPointer = false
  let width: CGFloat
  /// Rows before the list scrolls.
  var visibleRows = 6
  let onPoint: (Int) -> Void
  let onPick: (Int) -> Void

  /// Wider than a form's dropdown by this much on each side, as Raycast's is.
  static let overhang: CGFloat = 4
  private static let rowHeight: CGFloat = 36
  private static let inset: CGFloat = 8

  init(menu: FormMenu, width: CGFloat, onPoint: @escaping (Int) -> Void) {
    let shown = menu.shown
    self.init(
      filter: menu.filter, placeholder: menu.placeholder, rows: shown, highlight: menu.highlight,
      byPointer: menu.byPointer, width: width, onPoint: onPoint
    ) { if shown.indices.contains($0) { menu.pick(shown[$0].value) } }
  }

  init(
    filter: String, placeholder: String = "Search…", rows: [FormMenu.Choice], highlight: Int,
    byPointer: Bool = false, width: CGFloat, visibleRows: Int = 6,
    onPoint: @escaping (Int) -> Void, onPick: @escaping (Int) -> Void
  ) {
    self.filter = filter
    self.placeholder = placeholder
    self.rows = rows
    self.highlight = highlight
    self.byPointer = byPointer
    self.width = width
    self.visibleRows = visibleRows
    self.onPoint = onPoint
    self.onPick = onPick
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 0) {
        Text(filter.isEmpty ? placeholder : filter)
          .foregroundStyle(filter.isEmpty ? .tertiary : .primary)
          .lineLimit(1)
          .truncationMode(.head)
        // A caret, as the field the text appears to be typed into would show.
        Rectangle().fill(Color(nsColor: FocusingTextField.caretColor)).frame(width: 2, height: 16)
          .padding(.leading, filter.isEmpty ? 0 : 1)
        Spacer()
      }
      .font(.system(size: Metrics.cardFontSize))
      .padding(.horizontal, Self.inset * 2)
      .frame(height: 40)
      // Edge to edge, as Raycast's line under the search is.
      Divider().opacity(0.5)
      Group {
        if rows.isEmpty {
          Text("No Results").font(.system(size: Metrics.cardFontSize)).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity).frame(height: Self.rowHeight)
        } else if rows.count > visibleRows {
          ScrollViewReader { proxy in
            ScrollView { list }
              .thinScroller()
              .frame(
                height: CGFloat(visibleRows) * Self.rowHeight
                  // Whole rows show under a line too.
                  + (filter.isEmpty
                    && rows.prefix(visibleRows).dropFirst().contains(where: \.startsSection)
                    ? Self.inset * 2 + 1 : 0)
              )
              .onChange(of: highlight) { _, now in
                // Not for the pointer's: the rows would run on under it.
                if !byPointer { proxy.scrollTo(now) }
              }
              // On the next pass: nothing is laid out to scroll to as it appears.
              .onAppear { DispatchQueue.main.async { proxy.scrollTo(highlight) } }
          }
        } else {
          list
        }
      }
      .padding(Self.inset)
    }
    .frame(width: width)
    .floatingCard()
  }

  private var list: some View {
    VStack(spacing: 0) {
      ForEach(Array(rows.enumerated()), id: \.offset) { index, choice in
        // One view a row, line and all: scrolling to a row whose line is a view of its own
        // stops at the line.
        VStack(spacing: 0) {
          // No line over the first row, or while filtering, where the groups it parts are gone.
          if choice.startsSection, index > 0, filter.isEmpty {
            Divider().opacity(0.5).padding(.vertical, Self.inset)
              .padding(.horizontal, -Self.inset)
          }
          HStack(spacing: 8) {
            if let icon = choice.icon { Glyph(icon, pointSize: 13) }
            Text(choice.title).lineLimit(1)
          }
          .font(.system(size: Metrics.cardFontSize))
          .padding(.horizontal, Self.inset)
          .frame(maxWidth: .infinity, minHeight: Self.rowHeight, alignment: .leading)
          .background(
            RoundedRectangle(cornerRadius: Metrics.cardRowRadius)
              .fill(Color.primary.opacity(index == highlight ? 0.1 : 0))
          )
          .contentShape(RoundedRectangle(cornerRadius: Metrics.cardRowRadius))
          .onPointer { if $0 { onPoint(index) } }
          .onTapGesture { onPick(index) }
        }
        .id(index)
      }
    }
  }
}

/// A form an extension's command answered, laid out as Raycast's: labels on the right of
/// their column, every field the same width. ⌘↵ submits it.
private struct ExtensionFormView: View {
  @Bindable var model: LauncherModel
  let form: ExtensionForm
  /// The field with the keys, by its place in the form.
  @FocusState private var focus: Int?

  var body: some View {
    // shortcut: no scrolling, so fields past the panel's height are cut off; scroll once an
    // extension needs more than fit.
    formGrid {
      ForEach(Array(form.fields.enumerated()), id: \.offset) { index, field in
        if !ExtensionForm.shows(field, with: model.extensionFormValues) {
          EmptyView()
        } else if field.type == "separator" {
          formSeparator()
        } else if let name = field.name {
          // A text box's label beside its first line, where a field's is.
          GridRow(alignment: .top) {
            formLabel(field.title ?? "").frame(height: Metrics.formFieldHeight)
              .gridColumnAlignment(.trailing)
            control(for: field, named: name, at: index)
          }
          if let error = model.extensionFormErrors[name] {
            GridRow {
              Color.clear.frame(width: 1, height: 1)
              Text(error)
                .font(.system(size: Metrics.formLabelFontSize))
                .foregroundStyle(.red)
                .frame(width: Metrics.formFieldWidth, alignment: .leading)
            }
          }
        }
      }
    }
    // On the next pass: the search field it replaces is still first responder as it appears.
    .onAppear { DispatchQueue.main.async { focus = typed.first } }
    .onChange(of: model.extensionFormFocusRequest) { _, request in
      guard let request else { return }
      model.extensionFormFocusRequest = nil
      if let index = typed.first(where: { form.fields[$0].name == request }) { focus = index }
    }
    // A field a choice brought in is what's typed in next, as New Group's name is.
    .onChange(of: typed) { old, new in
      // On the next pass: the field only appears with this change.
      if let shown = new.first(where: { !old.contains($0) }) {
        DispatchQueue.main.async { focus = shown }
      }
    }
  }

  /// The fields Tab steps through, a dropdown among them, as Raycast's form has it.
  private var typed: [Int] {
    form.fields.indices.filter {
      ["text", "textarea", "dropdown"].contains(form.fields[$0].type)
        && ExtensionForm.shows(form.fields[$0], with: model.extensionFormValues)
    }
  }

  private func value(of name: String) -> Binding<String> {
    Binding {
      model.extensionFormValues[name] ?? ""
    } set: {
      model.extensionFormValues[name] = $0
    }
  }

  @ViewBuilder
  private func control(for field: ExtensionForm.Field, named name: String, at index: Int)
    -> some View
  {
    switch field.type {
    case "textarea":
      TextEditor(text: value(of: name))
        .scrollContentBackground(.hidden)
        .scrollIndicators(.never)
        .overlay(alignment: .topLeading) {
          if let placeholder = field.placeholder, model.extensionFormValues[name]?.isEmpty != false
          {
            Text(placeholder).foregroundStyle(Color(nsColor: .placeholderTextColor))
              // Where the text box starts its lines.
              .padding(.leading, 5)
              .allowsHitTesting(false)
          }
        }
        .padding(10)
        .frame(width: Metrics.formFieldWidth, height: Metrics.formTextAreaHeight)
        .field(isFocused: focus == index)
        .focused($focus, equals: index)
        .tabs(from: index, focus: $focus, among: typed)
    case "dropdown":
      let options = field.options ?? []
      FormDropdown(
        model: model, id: name,
        title: options.first { $0.value == model.extensionFormValues[name] }?.title ?? "",
        choices: options.map {
          FormMenu.Choice(title: $0.title, value: $0.value, startsSection: $0.section == true)
        },
        selected: model.extensionFormValues[name] ?? "",
        isFocused: focus == index, onFocus: { focus = index }
      ) { model.extensionFormValues[name] = $0 }
      .focused($focus, equals: index)
      .tabs(from: index, focus: $focus, among: typed)
    case "checkbox":
      Toggle(
        field.label ?? "",
        isOn: Binding {
          model.extensionFormValues[name] == "true"
        } set: {
          model.extensionFormValues[name] = $0 ? "true" : "false"
        }
      )
      .toggleStyle(.checkbox)
      .frame(
        width: Metrics.formFieldWidth, height: Metrics.formFieldHeight, alignment: .leading)
    default:
      TextField(field.placeholder ?? "", text: value(of: name))
        .focused($focus, equals: index)
        .tabs(from: index, focus: $focus, among: typed)
        .inputField(isFocused: focus == index)
        .frame(width: Metrics.formFieldWidth)
    }
  }
}

/// What a snippet can hold besides text, each with what it becomes on hover.
private struct PlaceholderList: View {
  let onInsert: (String) -> Void
  private let rows: [[(token: String, help: String)]] = [
    [
      ("{clipboard}", "What's copied"), ("{date}", "Today's date"),
      ("{time}", "The time now"),
    ],
    [
      ("{datetime}", "Date and time"), ("{day}", "The weekday"), ("{uuid}", "A new UUID"),
      ("{cursor}", "Where the caret lands"),
    ],
  ]

  /// What the chip under the pointer becomes, shown beside the heading. Not `.help`: its
  /// tooltip layer took the chips' clicks.
  @State private var hovered: String?

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 6) {
        Text("Placeholders").foregroundStyle(.secondary)
        if let hovered {
          Text("· \(hovered)").foregroundStyle(.tertiary)
        }
      }
      .font(.system(size: Metrics.formLabelFontSize))
      ForEach(rows.indices, id: \.self) { row in
        HStack(spacing: 6) {
          ForEach(rows[row], id: \.token) { placeholder in
            PlaceholderChip(token: placeholder.token, onInsert: onInsert) { isHovered in
              hovered = isHovered ? placeholder.help : nil
            }
          }
        }
      }
    }
  }
}

extension LauncherMode {
  /// The file search Space or `in` and Space switches to, named before the field as dupin's.
  fileprivate var chip: (symbol: String, title: String)? {
    switch self {
    case .files: ("folder", "Files")
    case .filesContent: ("doc.text.magnifyingglass", "In files")
    default: nil
    }
  }
}

/// What the search field searches, in the accent color before it.
private struct ModeChip: View {
  let symbol: String
  let title: String

  var body: some View {
    HStack(spacing: Metrics.modeChipSpacing) {
      Glyph(symbol, pointSize: Metrics.modeChipFontSize)
      Text(title).font(.system(size: Metrics.modeChipFontSize, weight: .medium))
    }
    .foregroundStyle(.tint)
    .padding(.horizontal, Metrics.barControlPadding)
    .frame(height: Metrics.barControlHeight)
    .background(
      Color.accentColor.opacity(0.16),
      in: RoundedRectangle(cornerRadius: Metrics.barControlRadius))
  }
}

/// A placeholder that, clicked, goes into the snippet where its caret last was.
private struct PlaceholderChip: View {
  let token: String
  let onInsert: (String) -> Void
  let onHover: (Bool) -> Void
  @State private var isHovered = false

  var body: some View {
    Button {
      onInsert(token)
    } label: {
      Text(verbatim: token)
        .font(.system(size: Metrics.placeholderChipFontSize, design: .monospaced))
        .foregroundStyle(.tint)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Color.accentColor.opacity(isHovered ? 0.22 : 0.12), in: Capsule())
        .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    .onPointer {
      isHovered = $0
      onHover($0)
    }
    .accessibilityLabel("Insert \(token)")
  }
}

extension View {
  /// For a text field on the panel's glass. SwiftUI gives the AppKit field under it a vibrant
  /// appearance there, yet nothing blends it, so the query turned gray once the field lost the
  /// keys and the placeholder dark while it had them. Without a material underneath, it takes
  /// the window's appearance and draws in the system's colors, as Raycast's fields do.
  func textInput() -> some View {
    environment(\.backgroundMaterial, nil)
      // Black as Raycast's typed text; SwiftUI's primary is a shade lighter.
      .foregroundStyle(Color(nsColor: .textColor))
  }

  /// Tab and ⇧Tab move through the form's fields in order, wrapping around: a panel that never
  /// activates its app gets no key view loop from AppKit, and the text box would type a tab.
  fileprivate func tabs<Field: CaseIterable & Hashable>(
    from field: Field, focus: FocusState<Field?>.Binding, among shown: [Field]? = nil
  ) -> some View {
    tabs(from: field, focus: focus, among: shown ?? Array(Field.allCases))
  }

  /// The same through `fields`, for a form whose fields aren't an enum's cases.
  fileprivate func tabs<Field: Hashable>(
    from field: Field, focus: FocusState<Field?>.Binding, among fields: [Field]
  ) -> some View {
    // Held keys repeat; ⇧Tab may arrive as backtab (U+0019) rather than Tab with ⇧.
    onKeyPress(keys: [.tab, KeyEquivalent("\u{19}")], phases: [.down, .repeat]) { press in
      // A Japanese input method uses Tab to pick a prediction while it's composing. The panel
      // is looked up: it takes keys without activating Ripcord, so NSApp.keyWindow can be nil.
      if (launcherPanel()?.firstResponder as? NSTextView)?.hasMarkedText() == true {
        return .ignored
      }
      let index = fields.firstIndex(of: field) ?? 0
      let backward = press.modifiers.contains(.shift) || press.key == KeyEquivalent("\u{19}")
      let step = backward ? fields.count - 1 : 1
      focus.wrappedValue = fields[(index + step) % fields.count]
      return .handled
    }
  }

  /// A form field's outline, as Raycast draws them: no fill, darker while it has focus.
  fileprivate func field(isFocused: Bool) -> some View {
    overlay(
      RoundedRectangle(cornerRadius: Metrics.formFieldRadius)
        .strokeBorder(Color.primary.opacity(isFocused ? 0.3 : 0.15), lineWidth: isFocused ? 2 : 1))
  }

  fileprivate func inputField(isFocused: Bool) -> some View {
    textFieldStyle(.plain)
      .textInput()
      .padding(.horizontal, Metrics.formFieldPadding)
      .frame(height: Metrics.formFieldHeight)
      .field(isFocused: isFocused)
  }
}

/// The placeholders Snippet.expand fills in, as typed in a snippet.
private let placeholderPattern = try? NSRegularExpression(
  pattern: #"\{(clipboard|date|time|datetime|day|uuid|cursor)\}"#)

/// Colors the placeholders in Create Snippet's text box in the accent color, so a mistyped one
/// shows. As the text storage's delegate, it colors within each edit, typed or set by SwiftUI,
/// so a placeholder is never drawn uncolored. Only attributes change: SwiftUI binds the
/// characters, which stay as they are.
final class PlaceholderHighlighter: NSObject, NSTextStorageDelegate {
  private weak var storage: NSTextStorage?
  /// `:` and a word in the text box offer emoji, as Raycast's text fields do.
  @MainActor private let emojiPicker = InlineEmojiPicker()

  /// SwiftUI's TextEditor leaves its text storage's delegate unset, so this takes it.
  @MainActor func attach() {
    guard storage == nil,
      let panel = launcherPanel(),
      let content = panel.contentView, let textView = snippetTextView(in: content),
      let storage = textView.textStorage, storage.delegate == nil
    else { return }
    emojiPicker.attach(to: textView)
    self.storage = storage
    storage.delegate = self
    // One edit, so the delegate call it sets off colors once and doesn't recurse.
    storage.beginEditing()
    Self.color(storage)
    storage.endEditing()
  }

  func textStorage(
    _ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions,
    range editedRange: NSRange, changeInLength delta: Int
  ) {
    Self.color(textStorage)
  }

  private static func color(_ storage: NSTextStorage) {
    let all = NSRange(location: 0, length: storage.length)
    storage.addAttribute(.foregroundColor, value: NSColor.textColor, range: all)
    for match in placeholderPattern?.matches(in: storage.string, range: all) ?? [] {
      storage.addAttribute(.foregroundColor, value: NSColor.controlAccentColor, range: match.range)
    }
  }
}

/// The panel, found among the app's windows: it takes keys without activating Ripcord.
@MainActor private func launcherPanel() -> NSWindow? {
  NSApp.windows.first { $0 is LauncherPanel && $0.isVisible }
}

/// The form's one multi-line editor; single-line fields edit through a shared field editor.
@MainActor private func snippetTextView(in view: NSView) -> NSTextView? {
  if let textView = view as? NSTextView, !textView.isFieldEditor, textView.isEditable {
    return textView
  }
  return view.subviews.lazy.compactMap { snippetTextView(in: $0) }.first
}

/// SF Symbols to choose a snippet's icon from, named as Raycast names its icons.
private let snippetIcons: [(name: String, symbol: String)] = [
  ("Blank Document", "doc"), ("Text Document", "doc.text"), ("Note", "note.text"),
  ("Quote", "quote.opening"), ("List", "list.bullet"), ("Checklist", "checklist"),
  ("Pencil", "pencil"), ("Signature", "signature"), ("Envelope", "envelope"),
  ("Paper Plane", "paperplane"), ("Message", "message"), ("Phone", "phone"), ("At", "at"),
  ("Person", "person"), ("People", "person.2"), ("Building", "building.2"), ("House", "house"),
  ("Location", "mappin.and.ellipse"), ("Globe", "globe"), ("Link", "link"),
  ("Calendar", "calendar"), ("Clock", "clock"), ("Alarm", "alarm"), ("Bell", "bell"),
  ("Key", "key"), ("Lock", "lock"), ("Number", "number"),
  ("Code", "chevron.left.forwardslash.chevron.right"),
  ("Terminal", "terminal"), ("Command", "command"), ("Keyboard", "keyboard"), ("Bug", "ant"),
  ("Hammer", "hammer"), ("Wrench", "wrench.adjustable"), ("Gear", "gearshape"),
  ("Light Bulb", "lightbulb"), ("Star", "star"), ("Heart", "heart"), ("Flag", "flag"),
  ("Bookmark", "bookmark"), ("Tag", "tag"), ("Pin", "pin"), ("Bolt", "bolt"), ("Flame", "flame"),
  ("Sparkles", "sparkles"), ("Magic Wand", "wand.and.stars"), ("Leaf", "leaf"),
  ("Sun", "sun.max"), ("Moon", "moon"), ("Cloud", "cloud"), ("Umbrella", "umbrella"),
  ("Coffee", "cup.and.saucer"), ("Fork & Knife", "fork.knife"), ("Cart", "cart"),
  ("Bag", "bag"), ("Credit Card", "creditcard"), ("Gift", "gift"), ("Book", "book"),
  ("Graduation Cap", "graduationcap"), ("Briefcase", "briefcase"), ("Folder", "folder"),
  ("Tray", "tray"), ("Archive", "archivebox"), ("Paperclip", "paperclip"),
  ("Checkmark", "checkmark.circle"), ("Question Mark", "questionmark.circle"),
  ("Info", "info.circle"), ("Warning", "exclamationmark.triangle"), ("Smile", "face.smiling"),
  ("Hand Wave", "hand.wave"), ("Thumbs Up", "hand.thumbsup"), ("Camera", "camera"),
  ("Photo", "photo"), ("Music", "music.note"), ("Film", "film"), ("Microphone", "mic"),
  ("Car", "car"), ("Airplane", "airplane"), ("Bike", "bicycle"), ("Bird", "bird"),
  ("Paw", "pawprint"), ("Brain", "brain"),
]

/// A searchable list of `snippetIcons`. ↑↓ move, Return picks, a click picks.
private struct IconPicker: View {
  @Binding var selection: String?
  let onClose: () -> Void
  @State private var query = ""
  @State private var highlighted = 0

  private var matches: [(name: String, symbol: String)] {
    query.isEmpty ? snippetIcons : snippetIcons.filter { $0.name.localizedStandardContains(query) }
  }

  var body: some View {
    VStack(spacing: 0) {
      // The panel's own field, which leaves arrows and Return to the input method while it's
      // composing, and takes focus as it appears.
      SearchField(
        text: query, placeholder: "Search…", fontSize: Metrics.cardFieldFontSize,
        onChange: {
          query = $0
          highlighted = 0
        },
        onCommand: { command in
          switch command {
          case .down: highlighted = min(highlighted + 1, max(matches.count - 1, 0))
          case .up: highlighted = max(highlighted - 1, 0)
          case .submit: pick(highlighted)
          case .cancel: onClose()
          default: break
          }
        }
      )
      .textInput()
      .padding(.horizontal, 14)
      .frame(height: 40)
      Divider().opacity(0.5)
      ScrollViewReader { proxy in
        ScrollView {
          LazyVStack(spacing: 0) {
            ForEach(Array(matches.enumerated()), id: \.element.symbol) { index, icon in
              HStack(spacing: 10) {
                Glyph(icon.symbol, pointSize: 14).frame(width: 20)
                Text(icon.name)
                Spacer()
              }
              .font(.system(size: Metrics.cardFontSize))
              .padding(.horizontal, Metrics.cardRowPadding)
              .frame(height: Metrics.cardRowHeight)
              .background(
                RoundedRectangle(cornerRadius: Metrics.cardRowRadius)
                  .fill(index == highlighted ? Color.primary.opacity(0.1) : .clear)
              )
              .contentShape(Rectangle())
              .onPointer { if $0 { highlighted = index } }
              .onTapGesture { pick(index) }
            }
          }
          .padding(Metrics.cardPadding)
        }
        .thinScroller()
        .onChange(of: highlighted) {
          if matches.indices.contains(highlighted) { proxy.scrollTo(matches[highlighted].symbol) }
        }
      }
    }
    .frame(width: 240, height: 300)
    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: Metrics.cardRadius))
    .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
  }

  private func pick(_ index: Int) {
    guard matches.indices.contains(index) else { return }
    // The blank document is the default, so it's stored as no icon.
    selection = matches[index].symbol == "doc" ? nil : matches[index].symbol
    onClose()
  }
}

/// A command's arguments beside the search bar, as Raycast shows them: Tab and ⇧Tab move
/// through every field, dropdowns too, and back to the search field; Esc goes back to it; ↑↓
/// still move the list from a text field, and Return runs the command.
private struct ArgumentFields: View {
  @Bindable var model: LauncherModel
  let path: String
  let arguments: [ScriptCommand.Argument]
  let onCommand: (SearchCommand) -> Void
  @FocusState private var focus: Int?
  /// ⇧Tab, which arrives as a key of its own.
  static let backTab = KeyEquivalent("\u{19}")
  /// Whether the focused field holds text an input method is still composing.
  static var isComposing: Bool {
    (NSApp.keyWindow?.firstResponder as? NSTextView)?.hasMarkedText() == true
  }

  var body: some View {
    HStack(spacing: Metrics.barSpacing) {
      ForEach(arguments.indices, id: \.self) { index in
        Group {
          if arguments[index].type == .dropdown {
            ArgumentDropdown(
              argument: arguments[index], value: chosen(at: index),
              isFocused: model.argumentDropdown == index,
              isOpen: model.argumentDropdown == index && model.argumentMenu != nil
            ) { onCommand(.toggleArgumentMenu(index)) }
          } else {
            textField(index)
          }
        }
        .anchorPreference(key: ArgumentAnchors.self, value: .bounds) { [index: $0] }
      }
    }
    .onChange(of: model.argumentFocusRequest, initial: true) { _, request in
      guard let request else { return }
      focus = request
      model.argumentFocusRequest = nil
      // Tabbed into, a field selects what it holds, so typing replaces it.
      DispatchQueue.main.async {
        (NSApp.keyWindow?.firstResponder as? NSTextView)?.selectAll(nil)
      }
    }
    // A dropdown has the keys: no text field keeps them.
    .onChange(of: model.argumentDropdown) { _, dropdown in
      if dropdown != nil { focus = nil }
    }
    .onChange(of: focus) { _, now in
      guard now != nil else { return }
      model.isEditingArgument = true
      // A text field clicked while a dropdown had the keys takes them.
      model.argumentDropdown = nil
      model.argumentMenu = nil
    }
    .onDisappear {
      // The row changed under a focused field: the search field takes it back.
      model.argumentDropdown = nil
      model.argumentMenu = nil
      guard model.isEditingArgument else { return }
      model.isEditingArgument = false
      model.searchFieldID += 1
    }
  }

  private func textField(_ index: Int) -> some View {
    Group {
      if arguments[index].type == .password {
        SecureField(arguments[index].placeholder, text: binding(index))
      } else {
        TextField(arguments[index].placeholder, text: binding(index))
      }
    }
    .textFieldStyle(.plain)
    .textInput()
    .font(.system(size: Metrics.barFontSize))
    .padding(.horizontal, Metrics.barControlPadding)
    // As wide as its placeholder, typed into or not, as Raycast's; narrower when a command has
    // many, so they stay inside the panel.
    .frame(
      minWidth: 90, idealWidth: width(index), maxWidth: width(index),
      minHeight: Metrics.barControlHeight, maxHeight: Metrics.barControlHeight
    )
    .barControl(isFocused: focus == index)
    .overlay(alignment: .topTrailing) { OptionalBadge(argument: arguments[index]) }
    .focused($focus, equals: index)
    .onSubmit { onCommand(.submit) }
    // While an input method composes, its keys pick candidates instead.
    .onKeyPress(keys: [.tab, Self.backTab]) { press in
      if Self.isComposing { return .ignored }
      onCommand(
        .moveArgument(
          from: index, back: press.key == Self.backTab || press.modifiers.contains(.shift)))
      return .handled
    }
    .onKeyPress(.upArrow) {
      if Self.isComposing { return .ignored }
      onCommand(.up)
      return .handled
    }
    .onKeyPress(.downArrow) {
      if Self.isComposing { return .ignored }
      onCommand(.down)
      return .handled
    }
  }

  /// The placeholder's width with the field's padding and the caret, at most 200 points.
  private func width(_ index: Int) -> CGFloat {
    let font = NSFont.systemFont(ofSize: Metrics.barFontSize)
    let text = (arguments[index].placeholder as NSString).size(withAttributes: [.font: font])
    return min(max(ceil(text.width) + 2 * Metrics.barControlPadding + 4, 90), 200)
  }

  private func binding(_ index: Int) -> Binding<String> {
    Binding(get: { chosen(at: index) }, set: { set($0, at: index) })
  }

  /// What's in the field at `index`: "" until something's typed or chosen.
  private func chosen(at index: Int) -> String {
    let values = model.argumentValues[path] ?? []
    return values.indices.contains(index) ? values[index] : ""
  }

  private func set(_ value: String, at index: Int) {
    let values = arguments.indices.map { $0 == index ? value : chosen(at: $0) }
    model.argumentValues[path] = values
  }
}

/// Where each argument field sits, by index, for the open dropdown's list to hang from.
private struct ArgumentAnchors: PreferenceKey {
  static let defaultValue: [Int: Anchor<CGRect>] = [:]
  static func reduce(value: inout [Int: Anchor<CGRect>], nextValue: () -> [Int: Anchor<CGRect>]) {
    value.merge(nextValue()) { $1 }
  }
}

/// Raycast's "?" on an argument that can be left empty.
private struct OptionalBadge: View {
  let argument: ScriptCommand.Argument

  var body: some View {
    if argument.optional == true {
      Text("?")
        .font(.system(size: Metrics.optionalBadgeFontSize, weight: .bold))
        .foregroundStyle(Color(nsColor: .windowBackgroundColor))
        .frame(width: 12, height: 12)
        .background(Circle().fill(Color.primary.opacity(0.75)))
        .offset(x: 4, y: -4)
        .accessibilityLabel("Optional")
    }
  }
}

/// An argument's dropdown, as Raycast's: its placeholder until a choice is made, ↑↓ step
/// through the choices, and Space, a letter or a click opens the list.
private struct ArgumentDropdown: View {
  let argument: ScriptCommand.Argument
  let value: String
  let isFocused: Bool
  let isOpen: Bool
  let onClick: () -> Void

  var body: some View {
    let title = argument.data?.first { $0.value == value }?.title
    Button(action: onClick) {
      HStack(spacing: 4) {
        // In the text fields' colors, so a dropdown's placeholder or choice reads as theirs do.
        Text(title ?? argument.placeholder)
          .foregroundStyle(
            title == nil ? Color(nsColor: .placeholderTextColor) : Color(nsColor: .textColor)
          )
          .textInput()
          .lineLimit(1)
          // A long choice is cut short rather than pushing the fields out of the panel.
          .frame(maxWidth: 160, alignment: .leading)
        Glyph(isOpen ? "chevron.up" : "chevron.down", pointSize: 10)
          .foregroundStyle(.secondary)
      }
      .font(.system(size: Metrics.barFontSize))
      .padding(.horizontal, Metrics.barControlPadding)
      .frame(height: Metrics.barControlHeight)
      // As wide as its title, as Raycast's: "English" narrower than "Select Language".
      .fixedSize()
      .barControl(isFocused: isFocused)
    }
    .buttonStyle(.plain)
    .overlay(alignment: .topTrailing) { OptionalBadge(argument: argument) }
  }
}

/// An argument dropdown's open list, as Raycast's: a search line on top, "-" for none, and
/// the choices, filtered by what's typed.
private struct ArgumentMenuCard: View {
  let model: LauncherModel
  let onCommand: (SearchCommand) -> Void
  /// The row the pointer lit, so the list doesn't scroll to it.
  @State private var pointed: Int?

  var body: some View {
    let highlight = model.argumentMenu?.highlight ?? 0
    DropdownCard(
      filter: model.argumentMenu?.filter ?? "",
      rows: model.argumentChoices.map { FormMenu.Choice(title: $0.title, value: $0.value) },
      highlight: highlight, byPointer: pointed == highlight, width: Self.width,
      // What fits under the header, over the list.
      visibleRows: 8,
      onPoint: {
        pointed = $0
        model.argumentMenu?.highlight = $0
      },
      onPick: { onCommand(.chooseArgument($0)) })
  }

  static let width: CGFloat = 200
}

/// A fullOutput Script Command's output, all of it, as a terminal shows it: monospaced and
/// selectable, so ⌘C copies a part.
private struct ScriptOutputView: View {
  let output: (title: String, output: String?, failed: Bool)

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 10) {
        Text(output.title).font(.system(size: Metrics.outputTitleFontSize, weight: .semibold))
          .foregroundStyle(output.failed ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
        Text(output.output ?? "Running…")
          .font(.system(size: Metrics.outputFontSize, design: .monospaced))
          .foregroundStyle(
            output.output == nil ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.primary)
          )
          .textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
      .padding(.horizontal, 20)
      .padding(.top, 12)
      // Clear of the footer and of the fade over it, so the last line rests in full.
      .padding(.bottom, LauncherController.footerFade)
    }
    .thinScroller(bottomFade: LauncherController.footerFade)
  }
}

/// An extension's details in the Store, as Raycast's Store shows one: its icon, title and
/// author, what it does and its commands, and beside them what it declares it uses, where its
/// source is, and its version. Return installs it; the panel's footer and ⌘K say so.
private struct StoreDetailView: View {
  let detail: StoreDetail

  var body: some View {
    let entry = detail.entry
    HStack(alignment: .top, spacing: 20) {
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          HStack(spacing: 14) {
            Group {
              if let icon = detail.icon.flatMap(ExtensionIconImage.image) {
                Image(nsImage: icon).resizable()
              } else {
                Glyph("square.grid.2x2.fill", pointSize: 26).foregroundStyle(.white)
                  .frame(maxWidth: .infinity, maxHeight: .infinity)
                  .background(Color.gray.gradient, in: RoundedRectangle(cornerRadius: 12))
              }
            }
            .frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 3) {
              HStack(spacing: 8) {
                Text(entry.title).font(.system(size: 22, weight: .bold))
                if entry.isOfficial {
                  // An author's pill with the list's rosette: said in words here, where there's room.
                  HStack(spacing: 3) {
                    Glyph("checkmark.seal.fill", pointSize: 11).foregroundStyle(.blue)
                    Text(Store.official).font(.system(size: 12, weight: .medium))
                      .foregroundStyle(.secondary)
                  }
                  .padding(.leading, 5).padding(.trailing, 7).frame(height: 20)
                  .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                }
              }
              Text(byline).font(.system(size: 13)).foregroundStyle(.secondary)
            }
          }
          if !entry.description.isEmpty {
            section("Description") { Text(entry.description).font(.system(size: 14)) }
          }
          if !entry.commands.isEmpty {
            section("Commands") {
              VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(entry.commands.enumerated()), id: \.offset) { _, command in
                  VStack(alignment: .leading, spacing: 1) {
                    Text(command.title).font(.system(size: 14, weight: .medium))
                    if !command.description.isEmpty {
                      Text(command.description).font(.system(size: 13))
                        .foregroundStyle(.secondary)
                    }
                  }
                }
              }
            }
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 14)
        // Clear of the footer and of the fade over it, so the last line rests in full.
        .padding(.bottom, LauncherController.footerFade)
      }
      .thinScroller(bottomFade: LauncherController.footerFade)
      VStack(alignment: .leading, spacing: 14) {
        section("Permissions") {
          if entry.permissions.isEmpty {
            Text("None declared").font(.system(size: 13)).foregroundStyle(.secondary)
          } else {
            VStack(alignment: .leading, spacing: 4) {
              ForEach(entry.permissions, id: \.self) {
                Text($0).font(.system(size: 13, design: .monospaced))
              }
            }
          }
        }
        section("Installed") {
          Text(detail.installed.map { $0.isEmpty ? "Yes" : $0 } ?? "No").font(.system(size: 13))
        }
        section("Source") {
          Text("ripcordapp/extensions/\(entry.path)").font(.system(size: 13))
            .foregroundStyle(.secondary)
        }
      }
      .frame(width: 210, alignment: .leading)
      .padding(.top, 14)
    }
    .padding(.horizontal, 22)
  }

  private var byline: String {
    let entry = detail.entry
    return
      ([
        entry.isOfficial ? "" : entry.author,
        entry.version.isEmpty ? "" : "Version \(entry.version)",
      ]
      + ["\(entry.commands.count) command\(entry.commands.count == 1 ? "" : "s")"])
      .filter { !$0.isEmpty }.joined(separator: " · ")
  }

  private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content)
    -> some View
  {
    VStack(alignment: .leading, spacing: 5) {
      Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
      content()
    }
  }
}

/// EmojiGrid's scroll view, for placing what it scrolls: the system's own `.scrollView` space
/// leaves the margin under the footer out of its bounds.
private let emojiGridSpace = "emojiGrid"

/// In EmojiGrid: faded at its edges one by one, as the result list fades its rows, so a selected
/// tile at the top's edge stays in full. Faded out, it's out of the pointer's reach too: SwiftUI
/// still hands a click to what it draws at no opacity.
private struct FadesInEmojiGrid: ViewModifier {
  @State private var isFadedOut = false

  func body(content: Content) -> some View {
    let covered = LauncherController.footerHeight
    content
      .visualEffect { content, proxy in content.opacity(Self.opacity(proxy, covered: covered)) }
      .onGeometryChange(for: Bool.self) {
        Self.opacity($0, covered: covered) == 0
      } action: {
        isFadedOut = $0
      }
      .allowsHitTesting(!isFadedOut)
  }

  nonisolated private static func opacity(_ proxy: GeometryProxy, covered: CGFloat) -> CGFloat {
    let frame = proxy.frame(in: .named(emojiGridSpace))
    let height = proxy.bounds(of: .named(emojiGridSpace))?.height ?? .infinity
    return rowOpacity(row: frame.minY...frame.maxY, visible: 0...height, covered: covered)
  }
}

extension View {
  fileprivate func fadesInEmojiGrid() -> some View { modifier(FadesInEmojiGrid()) }
}

/// Search Emoji & Symbols' grid, as Raycast lays it out: each section's name and count over
/// rows of rounded tiles.
private struct EmojiGrid: View {
  let model: LauncherModel
  let onCommand: (SearchCommand) -> Void

  var body: some View {
    let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: model.emojiColumns)
    // Once per body: each tile asking would flatten every section again.
    let selectedID = model.selected?.id
    return ScrollViewReader { proxy in
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 8) {
          ForEach(model.sections) { section in
            HStack(spacing: 8) {
              Text(section.title).foregroundStyle(.secondary)
              Text("\(section.results.count)").foregroundStyle(.tertiary)
            }
            .font(.system(size: Metrics.sectionFontSize, weight: .medium))
            .padding(.horizontal, 4)
            .padding(.top, 6)
            .fadesInEmojiGrid()
            LazyVGrid(columns: columns, spacing: 8) {
              ForEach(section.results) { result in
                tile(result, isSelected: result.id == selectedID)
                  .id(result.id)
                  .onTapGesture { onCommand(.activate(result.id)) }
                  .fadesInEmojiGrid()
              }
            }
          }
        }
        // Built afresh when the settings change; see LauncherModel.settingsVersion.
        .id(model.settingsVersion)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
      }
      // A margin, so a tile scrolled to stops above the floating footer, not under it.
      .contentMargins(.bottom, LauncherController.footerHeight, for: .scrollContent)
      .thinScroller()
      .coordinateSpace(.named(emojiGridSpace))
      .onChange(of: model.selection) {
        if let id = model.selected?.id { proxy.scrollTo(id) }
      }
    }
  }

  private func tile(_ result: SearchResult, isSelected: Bool) -> some View {
    Text(result.subtitle)
      .font(.system(size: Metrics.emojiTileFontSize))
      .frame(maxWidth: .infinity)
      .frame(height: 64)
      .background(
        RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(isSelected ? 0.12 : 0.05))
      )
      .overlay(
        RoundedRectangle(cornerRadius: 10)
          .strokeBorder(Color.primary.opacity(isSelected ? 0.55 : 0), lineWidth: 2)
      )
      .contentShape(RoundedRectangle(cornerRadius: 10))
      .accessibilityLabel(result.title)
  }
}

/// A list's filter dropdown at the search bar's end, as Raycast's: Clipboard History's All Types,
/// Search Snippets' All Tags, Search Emoji's All Categories and the Store's, which has Installed
/// set apart above it (`leading`). Hidden with nothing to choose. ⌘P or a click opens its list,
/// the one every dropdown draws.
private struct FilterMenu<Item: Hashable>: View {
  let model: LauncherModel
  let icon: String
  let allTitle: String
  /// What the pointer resting on it says it filters by: "Category".
  let noun: String
  let items: [Item]
  let selection: Item?
  let title: (Item) -> String
  var itemIcon: (Item) -> String? = { _ in nil }
  var leading: Item?
  let onSelect: (Item?) -> Void
  @State private var isHovered = false

  private var isOpen: Bool { model.formMenu?.id == FormMenu.filterID }

  /// Installed, then All, then the items; the picked one's place among them.
  private var all: [Item?] { (leading.map { [$0] } ?? []) + [nil] + items }

  var body: some View {
    if !items.isEmpty || leading != nil {
      HStack(spacing: 6) {
        Glyph(selection.flatMap(itemIcon) ?? icon)
        Text(selection.map(title) ?? allTitle).lineLimit(1)
        Glyph(isOpen ? "chevron.up" : "chevron.down", pointSize: 11)
      }
      .font(.system(size: Metrics.filterFontSize))
      .foregroundStyle(.secondary)
      .padding(.horizontal, 10)
      .frame(height: 30)
      .background(
        Color.primary.opacity(isHovered || isOpen ? 0.08 : 0),
        in: RoundedRectangle(cornerRadius: 8)
      )
      .contentShape(RoundedRectangle(cornerRadius: 8))
      .onPointer { isHovered = $0 }
      .onTapGesture { toggle() }
      .anchorPreference(key: FormMenuAnchor.self, value: .bounds) { isOpen ? $0 : nil }
      // What it does and its key, over it, while the pointer rests on it.
      .background {
        if isHovered, !isOpen {
          FloatingCard(placement: .aboveTrailing) {
            HStack(spacing: 8) {
              Text("Filter by \(noun)").font(.system(size: Metrics.cardFontSize))
              HStack(spacing: 2) {
                Keycap("⌘")
                Keycap("P")
              }
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .floatingCard(radius: 9)
          }
          .allowsHitTesting(false)
        }
      }
      .fixedSize()
      .onChange(of: model.filterMenuToggle) { toggle() }
      .onAppear { model.filterMenus += 1 }
      .onDisappear {
        model.filterMenus -= 1
        if isOpen { model.formMenu = nil }
      }
      .accessibilityElement()
      .accessibilityLabel("Filter by \(noun): \(selection.map(title) ?? allTitle)")
      .accessibilityAddTraits(.isButton)
    }
  }

  private func toggle() {
    guard !isOpen else {
      model.formMenu = nil
      return
    }
    let all = all
    let choices = all.enumerated().map { index, item in
      FormMenu.Choice(
        title: item.map(title) ?? allTitle, value: "\(index)",
        // One rule, under Installed where there is one, as Raycast's Store has it.
        startsSection: index == 1 && leading != nil,
        // All's own icon only beside items that have theirs.
        icon: item.map(itemIcon) ?? (items.contains { itemIcon($0) != nil } ? icon : nil))
    }
    var menu = FormMenu(
      id: FormMenu.filterID, choices: choices,
      placeholder: "Search \(Self.plural(noun))…", width: 230, trailing: true
    ) { value in
      model.formMenu = nil
      if let index = Int(value), all.indices.contains(index) { onSelect(all[index]) }
    }
    menu.highlight = all.firstIndex(of: selection) ?? 0
    model.formMenu = menu
  }

  private static func plural(_ noun: String) -> String {
    (noun.hasSuffix("y") ? noun.dropLast() + "ies" : noun + "s").lowercased()
  }
}

/// A Store category's icon, by Raycast's names for them; the rest get dots.
private func storeIcon(_ filter: Store.Filter) -> String {
  guard case .category(let name) = filter else { return "checkmark.circle" }
  let icons = [
    "Applications": "apps", "Communication": "message", "Data": "braces",
    "Design Tools": "palette", "Developer Tools": "terminal-2", "Documentation": "book",
    "Finance": "credit-card", "Fun": "mood-smile", "Media": "photo", "News": "file-text",
    "Productivity": "bolt", "Security": "shield-lock", "System": "settings", "Web": "world",
  ]
  return "outline/" + (icons[name] ?? "dots")
}

/// The selected snippet's text as saved, placeholders and all, then its details.
private struct SnippetPreview: View {
  let result: SearchResult
  let text: String

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ScrollView {
        Text(text)
          .font(.system(size: Metrics.previewFontSize))
          .textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .topLeading)
          .padding(16)
      }
      .thinScroller()
      .frame(height: 210)
      Divider().opacity(0.5)
      Information {
        detailRow("Name", index: 0) { Text(result.title) }
        if let keyword = result.keyword {
          detailRow("Keyword", index: 1) { Text(keyword) }
        }
        if !result.tags.isEmpty {
          detailRow("Tags", index: result.keyword == nil ? 1 : 2) {
            Text(result.tags.joined(separator: ", "))
          }
        }
      }
    }
  }
}

/// A preview's "Information" rows, scrolling under the floating footer as in Raycast.
private struct Information<Rows: View>: View {
  @ViewBuilder let rows: Rows

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 2) {
        Text("Information")
          .font(.system(size: Metrics.infoTitleFontSize, weight: .medium))
          .foregroundStyle(.secondary)
          .padding(.horizontal, 8)
          .padding(.bottom, 4)
        rows
      }
      .font(.system(size: Metrics.infoFontSize))
      .padding(.horizontal, 8)
      .padding(.top, 10)
      // Clear of the floating footer and of the fade over it, so the last row rests in full.
      .padding(.bottom, LauncherController.footerFade)
    }
    .thinScroller(bottomFade: LauncherController.footerFade)
  }
}

/// One striped label-and-value row of a preview's details.
private func detailRow<Value: View>(
  _ label: String, index: Int, @ViewBuilder value: () -> Value
) -> some View {
  HStack {
    Text(label).foregroundStyle(.secondary)
    Spacer()
    value()
  }
  .padding(.horizontal, 8)
  .frame(height: 24)
  .background(
    index.isMultiple(of: 2) ? Color.primary.opacity(0.025) : .clear,
    in: RoundedRectangle(cornerRadius: 6))
}

/// A clipboard image, decoded off the main thread at `maxPixelSize` and cached, so a screenshot
/// in the history never sits in memory at full size.
private struct Thumbnail: View {
  let url: URL
  let maxPixelSize: Int
  /// Fills its frame for the caller to crop, instead of fitting inside it.
  var fill = false
  var cornerRadius: CGFloat = 0
  @State private var image: NSImage?

  private static let cache = NSCache<NSString, NSImage>()
  private var key: NSString { "\(maxPixelSize)/\(url.path)" as NSString }

  var body: some View {
    Group {
      if let image {
        Image(nsImage: image).resizable()
          .aspectRatio(contentMode: fill ? .fill : .fit)
          .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
      } else {
        Color.clear
      }
    }
    .task(id: key) {
      // Cleared first: the view is reused when the selection moves to another image.
      image = Self.cache.object(forKey: key)
      if image != nil { return }
      let made = await Task.detached(priority: .userInitiated) {
        [url, maxPixelSize, fill] () -> CGImage? in
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        // Filling a square crops the long side, so decode with the short side at maxPixelSize.
        let fullSize = CGImageSourceCreateImageAtIndex(source, 0, nil).map {
          (long: max($0.width, $0.height), short: max(min($0.width, $0.height), 1))
        }
        let size =
          fill ? min(maxPixelSize * (fullSize.map { $0.long / $0.short } ?? 1), 2048) : maxPixelSize
        let options: [CFString: Any] = [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceThumbnailMaxPixelSize: size,
          kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
      }.value
      guard let made else { return }
      let thumbnail = NSImage(cgImage: made, size: .zero)
      Self.cache.setObject(thumbnail, forKey: key)
      image = thumbnail
    }
  }
}

private struct Footer: View {
  let selected: SearchResult?
  let mode: LauncherMode
  /// The command the panel is in, named on the left.
  let command: BuiltinCommand?
  /// The extension's command the panel is in, named there the same way.
  var extensionCommand: (title: String, icon: URL?)?
  /// The ⌘↵ button's title in an extension's form.
  var submitTitle = "Submit"
  let pasteTarget: String?
  let onCommand: (SearchCommand) -> Void

  var body: some View {
    HStack {
      if let extensionCommand {
        // An extension's command, with the extension's icon, as Raycast names it.
        HStack(spacing: 8) {
          if let icon = extensionCommand.icon { ExtensionIconImage(url: icon, size: 18) }
          Text(extensionCommand.title).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(.horizontal, 10)
        .frame(height: Metrics.footerControlHeight)
        .glassEffect(.regular, in: Capsule())
      } else if let command {
        // Names the command the panel is in, as Raycast's footer does.
        HStack(spacing: 8) {
          // The icon its row in the root search has, a picture included.
          IconTile(art: command.art, side: 18, glyphSize: 10)
          // The emoji picked too, as Raycast names it beside the command.
          Text(
            mode == .emoji
              ? [command.title, selected?.title].compactMap { $0 }.joined(separator: " – ")
              : command.title
          )
          .foregroundStyle(.secondary)
          .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .frame(height: Metrics.footerControlHeight)
        .glassEffect(.regular, in: Capsule())
      } else {
        HoverButton {
          onCommand(.toggleMenu(root: true))
        } label: {
          // Tabler's menu-deep, mirrored to line up on the left as Raycast's lines do.
          Glyph("equal", pointSize: 15)
            .foregroundStyle(.secondary)
            .scaleEffect(x: -1)
            .frame(width: Metrics.footerControlHeight, height: Metrics.footerControlHeight)
        }
        .glassEffect(.regular.interactive(), in: Circle())
        .accessibilityLabel("Ripcord menu")
      }
      Spacer()
      HStack(spacing: 2) {
        if mode.isForm {
          HoverButton {
            onCommand(.submit)
          } label: {
            HStack(spacing: 6) {
              Text(
                mode == .quicklinkForm
                  ? "Save Quicklink"
                  : mode == .extensionForm
                    ? submitTitle : mode == .clipForm ? "Save" : "Save Snippet")
              HStack(spacing: 2) {
                Keycap("⌘")
                Keycap("↵")
              }
            }
            .padding(.horizontal, 10)
            .frame(height: Metrics.footerControlHeight - 6)
          }
        } else if let selected {
          HoverButton {
            onCommand(.submit)
          } label: {
            HStack(spacing: 6) {
              Text(
                title(
                  of: selected.action, else: selected.actions.first?.title ?? "", pasteTarget))
              Keycap("↵")
            }
            .padding(.horizontal, 10)
            .frame(height: Metrics.footerControlHeight - 6)
          }
        }
        if !mode.isForm {
          actionsButton
        }
      }
      .padding(.horizontal, 3)
      .frame(height: Metrics.footerControlHeight)
      .glassEffect(.regular, in: Capsule())
    }
    .font(.system(size: Metrics.footerFontSize))
    .padding(.horizontal, 8)
    .frame(height: LauncherController.footerHeight)
    .background(DragArea())
  }

  private var actionsButton: some View {
    HoverButton {
      onCommand(.toggleMenu(root: false))
    } label: {
      HStack(spacing: 6) {
        Text("Actions").foregroundStyle(.secondary)
        HStack(spacing: 2) {
          Keycap("⌘")
          Keycap("K")
        }
      }
      .padding(.horizontal, 10)
      .frame(height: Metrics.footerControlHeight - 6)
    }
  }
}

/// A confirmation over a dimmed panel: the command's icon over the question, then Cancel and a red
/// Delete. The panel takes Esc and Return for it.
private struct ConfirmationCard: View {
  let confirmation: Confirmation
  let onCommand: (SearchCommand) -> Void

  private var art: IconTile.Art {
    switch confirmation.icon {
    case .command(let command): .glyph(command.symbol, command.color)
    case .system(let action): .glyph(action.symbol, .gray)
    case .script: .glyph("terminal", .gray)
    case .file(let url):
      url.flatMap(ExtensionIconImage.image).map(IconTile.Art.image)
        ?? .glyph("square.grid.2x2.fill", .gray)
    }
  }

  var body: some View {
    ZStack {
      // A click outside the card cancels, as Esc does.
      Color.black.opacity(0.2)
        .contentShape(Rectangle())
        .onTapGesture { onCommand(.cancel) }
      AlertCard(
        art: art, title: confirmation.title,
        message: confirmation.message, confirmTitle: confirmation.confirmTitle,
        isDestructive: confirmation.isDestructive, onCancel: { onCommand(.cancel) },
        onConfirm: { onCommand(.submit) })
    }
  }
}

/// Empty space that moves the panel when dragged, like Raycast's window background.
private struct DragArea: View {
  var body: some View {
    Color.clear.contentShape(Rectangle()).gesture(WindowDragGesture())
  }
}

/// Tells whether the pointer is over a view, whatever window has the keys: SwiftUI's `onHover`
/// says nothing in a window that isn't key, as a dropdown's list never is, nor while another app
/// is the active one, as it is under the panel.
private struct PointerArea: NSViewRepresentable {
  let onChange: (Bool) -> Void

  func makeNSView(context: Context) -> Tracker { Tracker() }
  func updateNSView(_ view: Tracker, context: Context) { view.onChange = onChange }

  final class Tracker: NSView {
    var onChange: (Bool) -> Void = { _ in }

    override func updateTrackingAreas() {
      super.updateTrackingAreas()
      trackingAreas.forEach(removeTrackingArea)
      addTrackingArea(
        NSTrackingArea(
          rect: .zero,
          options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
          owner: self))
    }

    /// Where the pointer last was when it moved, over any of these.
    private static var lastMoved = NSPoint.zero

    override func mouseMoved(with event: NSEvent) { Self.lastMoved = NSEvent.mouseLocation }

    override func mouseEntered(with event: NSEvent) {
      // Only a pointer that moved in: a row scrolled under a resting one would take the
      // highlight back from the keys.
      let here = NSEvent.mouseLocation
      guard here != Self.lastMoved else { return }
      Self.lastMoved = here
      onChange(true)
    }
    override func mouseExited(with event: NSEvent) { onChange(false) }
    // Clicks are for the view it lies over.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
  }
}

extension View {
  /// `onHover` that also works in a window without the keys. Every control in the panel that
  /// answers the pointer uses this one.
  func onPointer(_ onChange: @escaping (Bool) -> Void) -> some View {
    // Tracking needs no hit testing, and a button under it keeps its clicks.
    overlay(PointerArea(onChange: onChange).allowsHitTesting(false))
  }
}

/// A footer button that lights up a capsule under the pointer, as Raycast's footer does.
private struct HoverButton<Label: View>: View {
  let action: () -> Void
  @ViewBuilder let label: Label
  @State private var isHovered = false

  var body: some View {
    Button(action: action) {
      label
        .background(Capsule().fill(Color.primary.opacity(isHovered ? 0.08 : 0)))
        .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    .onPointer { isHovered = $0 }
  }
}

/// Raycast's action panel: a floating list with a title and each item's shortcut.
private struct MenuCard: View {
  let menu: OpenMenu
  let pasteTarget: String?
  /// The app a paste lands in, whose icon its rows show.
  let pasteApp: URL?
  let onCommand: (SearchCommand) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: Metrics.cardRowSpacing) {
      Text(menu.title)
        .font(.system(size: Metrics.cardTitleFontSize, weight: .medium))
        .foregroundStyle(.secondary)
        .padding(.horizontal, Metrics.cardRowPadding)
        .padding(.vertical, 6)
      // Long menus scroll, so the card stays inside the panel with its search line.
      let rows = menu.shown
      Group {
        if rows.count > Self.visibleRows {
          // Following the selection as the arrows move it past the rows in view.
          ScrollViewReader { proxy in
            ScrollView { items(rows) }.thinScroller()
              .frame(
                height: CGFloat(Self.visibleRows)
                  * (Metrics.cardRowHeight + Metrics.cardRowSpacing)
              )
              .onChange(of: menu.selection) { _, now in proxy.scrollTo(now, anchor: .center) }
          }
        } else {
          items(rows)
        }
      }
      if rows.isEmpty {
        Text("No Results").font(.system(size: Metrics.cardFontSize)).foregroundStyle(.secondary)
          .frame(maxWidth: .infinity).frame(height: Metrics.cardRowHeight)
      }
      // Raycast's "Search for actions…": typing while the menu is open lands here.
      Divider().opacity(0.5).padding(.top, 4)
      HStack(spacing: 0) {
        Text(menu.filter.isEmpty ? "Search for actions…" : menu.filter)
          .foregroundStyle(menu.filter.isEmpty ? .tertiary : .primary)
          .lineLimit(1)
          .truncationMode(.head)
        if !menu.filter.isEmpty {
          // A caret, as the field the text appears to be typed into would show.
          Rectangle().fill(Color(nsColor: FocusingTextField.caretColor)).frame(width: 2, height: 16)
        }
        Spacer()
      }
      .font(.system(size: Metrics.cardFontSize))
      .padding(.horizontal, Metrics.cardRowPadding)
      .frame(height: Metrics.cardRowHeight)
    }
    .padding(Metrics.cardPadding)
    // Room for "Open in Visual Studio Code" and its keys on one line.
    .frame(width: Metrics.cardWidth)
    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: Metrics.cardRadius))
  }

  /// Rows before the list scrolls: what fits over the panel's list with the search line.
  private static let visibleRows = 9

  private func items(_ rows: [MenuAction]) -> some View {
    VStack(alignment: .leading, spacing: Metrics.cardRowSpacing) {
      ForEach(Array(rows.enumerated()), id: \.offset) { index, item in
        if item.startsSection, index > 0 {
          Divider().opacity(0.5).padding(.vertical, 4)
        }
        Button {
          onCommand(.runMenuItem(index))
        } label: {
          HStack(spacing: 10) {
            if let icon = menuIcon(item, pasteApp: pasteApp) {
              Image(nsImage: icon).resizable().frame(width: 18, height: 18)
            } else {
              Glyph(item.symbol, pointSize: 13)
                .frame(width: 18)
                // For the SF Symbol fallback: text.cursor draws あ under a Japanese locale.
                .environment(\.locale, Locale(identifier: "en"))
                .foregroundStyle(item.isDestructive ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
            }
            Text(title(of: item.action, else: item.title, pasteTarget))
              .lineLimit(1)
              .foregroundStyle(item.isDestructive ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
            Spacer(minLength: 12)
            HStack(spacing: 3) {
              ForEach(Array(item.shortcut.map(String.init).enumerated()), id: \.offset) {
                Keycap($0.element)
              }
            }
          }
          .font(.system(size: Metrics.cardFontSize))
          .padding(.horizontal, Metrics.cardRowPadding)
          .frame(height: Metrics.cardRowHeight)
          .background(
            RoundedRectangle(cornerRadius: Metrics.cardRowRadius)
              .fill(index == menu.selection ? Color.primary.opacity(0.1) : .clear)
          )
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .id(index)
        // The pointer moves the selection, so Return and the click agree.
        .onPointer { if $0 { onCommand(.selectMenuItem(index)) } }
      }
    }
  }
}

/// Raycast's Set Hotkey… and Set Alias… card: what's being set, the keys held or the alias
/// field, and the row it's for with what Esc and Return do.
private struct ConfigureEditorCard: View {
  let editor: ConfigureEditor
  let onCommand: (SearchCommand) -> Void
  /// The pointer over a key: a click changes both, so both light up.
  @State private var keysHovered = false

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(editor.kind == .hotkey ? "Set Hotkey…" : "Set Alias…")
        .font(.system(size: Metrics.cardTitleFontSize, weight: .medium))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 16)
        .padding(.top, 12)
      Group {
        switch editor.kind {
        case .alias:
          SearchField(
            text: editor.alias, placeholder: "Enter Alias…", fontSize: Metrics.cardFieldFontSize,
            onChange: { onCommand(.editAlias($0)) }, onCommand: onCommand
          )
          .textInput()
          .padding(.horizontal, Metrics.cardRowPadding)
          .frame(height: Metrics.cardRowHeight)
          .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.primary.opacity(0.25)))
          .padding(16)
        case .hotkey:
          VStack(spacing: 8) {
            Text(hotkeyCaption)
              .font(.system(size: Metrics.cardCaptionFontSize))
              .foregroundStyle(.secondary)
            HStack(spacing: 4) {
              ForEach(Array(shownKeys.enumerated()), id: \.offset) { _, key in
                CardKey(
                  label: key, isLit: canCycleSide && keysHovered,
                  onClick: canCycleSide ? { onCommand(.cycleHotkeySide) } : nil,
                  onHover: { keysHovered = $0 })
              }
            }
            .opacity(isExample ? 0.6 : 1)
            Group {
              if let problem = editor.problem {
                Text(problem).foregroundStyle(.red)
              } else if isExample {
                Text("Double Tap").foregroundStyle(.tertiary)
              } else if canCycleSide {
                HStack(spacing: 4) {
                  Text("or click keys to edit further")
                  // Raycast's ⓘ explains the click; Ripcord's names the sides it cycles.
                  Glyph("info.circle", pointSize: Metrics.cardCaptionFontSize)
                    .help("Click a key to switch between the left side, the right side and either.")
                }
                .foregroundStyle(.tertiary)
              } else {
                Text(" ")
              }
            }
            .font(.system(size: Metrics.cardCaptionFontSize))
          }
          .frame(maxWidth: .infinity)
          .frame(height: 104)
          // Keys shown instead may be under the pointer without its having entered them.
          .onChange(of: canCycleSide) { keysHovered = false }
        }
      }
      Divider().opacity(0.5)
      HStack(spacing: 8) {
        ResultIcon(result: editor.row).scaleEffect(0.75).frame(width: 18, height: 18)
        Text(editor.row.title).font(.system(size: Metrics.cardFooterFontSize)).lineLimit(1)
        Spacer(minLength: 12)
        if editor.kind == .alias {
          hint("Close", "Esc")
          hint("Save", "↵")
        } else {
          hint("Back", "Esc")
          // Not while keys are held, as Raycast's.
          if editor.modifiers.isEmpty { hint("Close", "↵") }
        }
      }
      .padding(.horizontal, 14)
      .frame(height: 40)
    }
    .frame(width: Metrics.cardWidth)
    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: Metrics.cardRadius))
  }

  /// The modifiers held, in macOS's order, each as R⇧ or L⇧ when only one side is down.
  private var heldKeys: [String] {
    // IOKit's device bits for each modifier's left and right key.
    let keys: [(NSEvent.ModifierFlags, String, left: UInt, right: UInt)] = [
      (.control, "⌃", 0x1, 0x2000), (.option, "⌥", 0x20, 0x40), (.shift, "⇧", 0x2, 0x4),
      (.command, "⌘", 0x8, 0x10),
    ]
    let raw = editor.modifiers.rawValue
    return keys.filter { editor.modifiers.contains($0.0) }.map { key in
      switch (raw & key.left != 0, raw & key.right != 0) {
      case (true, false): "L" + key.1
      case (false, true): "R" + key.1
      default: key.1
      }
    }
  }

  /// The modifiers being held, else the hotkey set, else Raycast's example.
  private var shownKeys: [String] {
    if !heldKeys.isEmpty { return heldKeys }
    return editor.hotkey.flatMap(Hotkey.init)?.keycaps ?? ["⌘", "⌘"]
  }

  private var isExample: Bool { heldKeys.isEmpty && editor.hotkey == nil }

  /// A double tap set, whose keys a click moves to the next side.
  private var canCycleSide: Bool {
    heldKeys.isEmpty && editor.hotkey.flatMap(Hotkey.init)?.isDoubleTap == true
  }

  /// Nothing while keys are held, as Raycast's.
  private var hotkeyCaption: String {
    if !heldKeys.isEmpty { return " " }
    return isExample ? "e.g." : "Press ⌫ to delete"
  }

  private func hint(_ title: String, _ key: String) -> some View {
    HStack(spacing: 5) {
      Text(title).font(.system(size: Metrics.cardFooterFontSize)).foregroundStyle(.secondary)
      Keycap(key)
    }
  }
}

/// The picture for a menu item that has one, as Raycast shows them: the app it opens or pastes
/// in, Finder for the Finder items, GitHub's mark for a page there; nil keeps its SF Symbol.
private func menuIcon(_ item: MenuAction, pasteApp: URL?) -> NSImage? {
  switch item.action {
  case .openWith(_, let app): return appIcon(app)
  case let action where action.landsInApp: return pasteApp.map(appIcon)
  case .open(let url) where url.host() == "github.com":
    return Bundle.main.image(forResource: "GitHub")
  case _ where item.symbol == "folder":
    return appIcon(URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"))
  // Open in Browser: the default browser's icon, as Raycast shows it.
  case .open(let url) where ["safari", "globe"].contains(item.symbol):
    return NSWorkspace.shared.urlForApplication(toOpen: url).map(appIcon)
  default: return nil
  }
}

/// "Paste to Rex" rather than "Paste to App", naming the app the paste lands in; "Paste as
/// Plain Text to Rex" keeps its words. A row named otherwise, as a skin tone's "👍  Light", stays.
func title(
  of action: SearchResult.Action, else fallback: String, _ pasteTarget: String?
) -> String {
  guard action.isPaste, let pasteTarget, fallback.hasPrefix("Paste") else { return fallback }
  guard fallback.hasSuffix(" to App") else { return "Paste to \(pasteTarget)" }
  return fallback.dropLast("App".count) + pasteTarget
}

/// A key in Set Hotkey…: R⇧ with its side small, as Raycast draws it, lit while a click on it
/// would do something.
private struct CardKey: View {
  let label: String
  let isLit: Bool
  let onClick: (() -> Void)?
  let onHover: (Bool) -> Void

  var body: some View {
    let key = Keycap.text(label, sideSize: Metrics.cardKeySideFontSize)
      .font(.system(size: Metrics.cardKeyFontSize, weight: .medium))
      .frame(minWidth: 22, minHeight: 22)
      .padding(.horizontal, label.count > 1 ? 4 : 0)
      .background(
        Color.primary.opacity(isLit ? 0.16 : 0.08), in: RoundedRectangle(cornerRadius: 5))
    if let onClick {
      Button(action: onClick) { key.contentShape(Rectangle()) }
        .buttonStyle(.plain)
        .onPointer(onHover)
    } else {
      key
    }
  }
}

struct Keycap: View {
  let label: String

  init(_ label: String) { self.label = label }

  /// `label` with a double tap's L or R before its modifier drawn at `sideSize`, as Raycast's R⇧.
  static func text(_ label: String, sideSize: CGFloat) -> Text {
    guard label.count == 2, let side = label.first, "LR".contains(side),
      let symbol = label.last, "⌃⌥⇧⌘".contains(symbol)
    else { return Text(label) }
    return Text(
      "\(Text(String(side)).font(.system(size: sideSize, weight: .semibold)))\(Text(String(symbol)))"
    )
  }

  /// ↵ drawn as SF Symbols' return: the font's ↵ sits above ⌘ and the other modifiers.
  private var text: Text {
    label.reduce(Text("")) { text, character in
      let piece =
        character == "↵"
        ? Text(
          Tabler.image("return", size: 11).map { Image(nsImage: $0).renderingMode(.template) }
            ?? Image(systemName: "return")
        ).font(.system(size: Metrics.keycapGlyphFontSize, weight: .semibold))
        : Text(String(character))
      return Text("\(text)\(piece)")
    }
  }

  var body: some View {
    // Filled and softly edged, like Raycast's keycaps.
    (label.contains("↵")
      ? text : Self.text(label, sideSize: Metrics.keycapSideFontSize))
      .font(.system(size: Metrics.keycapFontSize, weight: .medium))
      .foregroundStyle(.secondary)
      .padding(.horizontal, 4)
      .frame(minWidth: 18, minHeight: 18)
      .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 4))
      .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.primary.opacity(0.12)))
  }
}

extension SearchResult.Kind {
  var label: String {
    switch self {
    case .application: "Application"
    case .calculator: "Calculator"
    case .quicklink: "Quicklink"
    case .command: "Command"
    case .text: "Text"
    case .image: "Image"
    case .file: "File"
    case .snippet: "Snippet"
    case .emoji: "Emoji"
    case .draft: "Draft"
    case .script: "Script Command"
    case .note: "Note"
    case .line: "Line"
    case .extensionItem: "Item"
    case .storeExtension: "Extension"
    }
  }
}

/// An AppKit text field, because only `doCommandBy` hands over arrows and Return after the input
/// method has had them, so Japanese IME composition keeps working. Settings' alias cells use it
/// too, for its bare look and its taking focus as it appears.
struct SearchField: NSViewRepresentable {
  let text: String
  let placeholder: String
  var fontSize: CGFloat = Metrics.queryFontSize
  /// ← and → move a grid's selection instead of the caret.
  var sidewaysArrows = false
  /// ⇧ and an arrow go to `onCommand` as the arrow, ⇧ read from the event, not to the caret.
  var shiftArrows = false
  /// Tab and ⇧Tab go to `onCommand` as .nextField and .previousField, not to other controls.
  var takesTab = false
  /// Remounted with text, the caret lands at its end instead of selecting it all.
  var caretAtEnd = false
  /// A change takes the focus back to the field, as when a reused window opens again.
  var focusRequest = 0
  let onChange: (String) -> Void
  let onCommand: (SearchCommand) -> Void
  /// When the field stops being edited, as when another control is clicked.
  var onEnd: () -> Void = {}
  /// When the field takes the focus, clicked or remounted.
  var onFocus: () -> Void = {}

  func makeNSView(context: Context) -> FocusingTextField {
    let field = FocusingTextField()
    field.caretAtEnd = caretAtEnd
    field.isBordered = false
    field.drawsBackground = false
    field.focusRingType = .none
    field.font = .systemFont(ofSize: fontSize)
    // Black as Raycast's query; controlTextColor is a shade lighter.
    field.textColor = .textColor
    field.cell?.isScrollable = true
    field.delegate = context.coordinator
    return field
  }

  func updateNSView(_ field: FocusingTextField, context: Context) {
    context.coordinator.parent = self
    field.onFocus = onFocus
    if context.coordinator.focusRequest != focusRequest {
      context.coordinator.focusRequest = focusRequest
      // Once the window it's in is key again.
      DispatchQueue.main.async { field.window?.makeFirstResponder(field) }
    }
    if field.placeholderString != placeholder { field.placeholderString = placeholder }
    let isComposing = (field.currentEditor() as? NSTextView)?.hasMarkedText() ?? false
    if !isComposing, field.stringValue != text { field.stringValue = text }
  }

  func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

  final class Coordinator: NSObject, NSTextFieldDelegate {
    var parent: SearchField
    var focusRequest = 0

    init(parent: SearchField) { self.parent = parent }

    func controlTextDidChange(_ notification: Notification) {
      guard let field = notification.object as? NSTextField else { return }
      parent.onChange(field.stringValue)
    }

    func controlTextDidEndEditing(_ notification: Notification) {
      parent.onEnd()
    }

    func control(
      _ control: NSControl, textView: NSTextView, doCommandBy selector: Selector
    ) -> Bool {
      let command: SearchCommand? =
        switch selector {
        case #selector(NSResponder.moveUp(_:)): .up
        case #selector(NSResponder.moveDown(_:)): .down
        case #selector(NSResponder.moveLeft(_:)) where parent.sidewaysArrows: .left
        case #selector(NSResponder.moveRight(_:)) where parent.sidewaysArrows: .right
        case #selector(NSResponder.moveUpAndModifySelection(_:)) where parent.shiftArrows: .up
        case #selector(NSResponder.moveDownAndModifySelection(_:)) where parent.shiftArrows: .down
        case #selector(NSResponder.moveLeftAndModifySelection(_:)) where parent.shiftArrows: .left
        case #selector(NSResponder.moveRightAndModifySelection(_:)) where parent.shiftArrows:
          .right
        // ⌥↵ arrives as the second, so it reaches the Return variants too.
        case #selector(NSResponder.insertNewline(_:)),
          #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)):
          .submit
        case #selector(NSResponder.cancelOperation(_:)): .cancel
        case #selector(NSResponder.insertTab(_:)) where parent.takesTab: .nextField
        case #selector(NSResponder.insertBacktab(_:)) where parent.takesTab: .previousField
        default: nil
        }
      guard let command else { return false }
      parent.onCommand(command)
      return true
    }
  }
}

final class FocusingTextField: NSTextField {
  /// The app icon's orange.
  static let caretColor = NSColor(red: 1, green: 0.353, blue: 0.122, alpha: 1)

  var caretAtEnd = false
  var onFocus: () -> Void = {}

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    window?.makeFirstResponder(self)
    guard caretAtEnd else { return }
    // After its text is set, which comes once it's in the window.
    DispatchQueue.main.async { [weak self] in
      guard let self, let editor = currentEditor() else { return }
      editor.selectedRange = NSRange(location: (stringValue as NSString).length, length: 0)
    }
  }

  /// The orange caret from the app icon.
  override func becomeFirstResponder() -> Bool {
    let became = super.becomeFirstResponder()
    if became { onFocus() }
    if let editor = currentEditor() as? NSTextView {
      editor.insertionPointColor = Self.caretColor
      // The window's shared field editor paints a white well behind the text; this field is
      // bare, like the panel it sits in.
      editor.drawsBackground = false
      editor.backgroundColor = .clear
    }
    return became
  }
}

extension SearchResult.Action {
  var isPaste: Bool {
    switch self {
    case .clip(_, .paste), .clip(_, .pasteOtherFormat), .snippet(_, .paste),
      .emoji(_, _, .paste):
      true
    default: false
    }
  }

  /// Types into the app in front, so its ⌘K row shows that app's icon; wider than `isPaste`,
  /// whose rows are renamed "Paste to …".
  var landsInApp: Bool {
    switch self {
    case .pasteText, .clip(_, .pasteKeepingOpen), .emoji(_, _, .pasteKeepingOpen): true
    default: isPaste
    }
  }
}

extension LauncherMode {
  fileprivate var placeholder: String {
    switch self {
    case .root: "Search apps, calculate, open Quicklinks…"
    case .clipboard: "Search Clipboard History…"
    case .snippets: "Search Snippets…"
    case .extensionImage: ""
    case .emoji: "Search Emoji & Symbols…"
    case .notes: "Search Notes…"
    case .snippetForm, .quicklinkForm, .extensionForm, .clipForm: ""
    case .quicklinks: "Search Quicklinks…"
    case .scriptCommands: "Search Script Commands…"
    case .runningApps: "Search running apps…"
    case .files: "Search Files…"
    case .filesContent: "Search inside files…"
    case .extensionCalendar: "Pick Date"
    case .scriptOutput: "Script Output"
    case .pick: "Pick a Line…"
    case .extensionList: "Search…"
    case .store: "Search Store for Extensions…"
    case .storeDetail: ""
    }
  }
}

/// A link's favicon in a row, once fetched; `placeholder` until then, or with link previews off.
private struct LinkIcon<Placeholder: View>: View {
  let url: URL?
  @ViewBuilder let placeholder: () -> Placeholder

  var body: some View {
    if let url, let icon = LinkPreviews.shared.icon(for: url) {
      Thumbnail(url: icon, maxPixelSize: 64)
        .frame(width: 24, height: 24)
        .clipShape(RoundedRectangle(cornerRadius: 5))
    } else {
      placeholder()
    }
  }
}

/// The calendar's month, six weeks of it: a click picks a day, ⌘-click adds or takes out one,
/// ⇧-click picks the days from the last one clicked, and a double-click does what Return does.
/// While marking with Space, a ring shows where the arrows have taken the cursor.
private struct DateGrid: View {
  let dates: DateSelection
  let onCommand: (SearchCommand) -> Void

  var body: some View {
    let calendar = dates.calendar
    // Rotated to the week's first day, as the grid is.
    let symbols = calendar.veryShortStandaloneWeekdaySymbols
    let first = calendar.firstWeekday - 1
    let weekdays = Array(symbols[first...] + symbols[..<first])
    VStack(spacing: 2) {
      HStack {
        HoverButton {
          onCommand(.showMonth(-1))
        } label: {
          Glyph("chevron.left", pointSize: 13).frame(width: 28, height: 28)
        }
        .accessibilityLabel("Previous Month")
        Spacer()
        Text(dates.month.formatted(.dateTime.year().month(.wide)))
          .font(.system(size: 14, weight: .semibold))
        Spacer()
        HoverButton {
          onCommand(.showMonth(1))
        } label: {
          Glyph("chevron.right", pointSize: 13).frame(width: 28, height: 28)
        }
        .accessibilityLabel("Next Month")
      }
      HStack(spacing: 0) {
        ForEach(weekdays.indices, id: \.self) { index in
          Text(weekdays[index])
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
        }
      }
      .frame(height: 20)
      let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)
      LazyVGrid(columns: columns, spacing: 0) {
        ForEach(dates.grid, id: \.self) { day in
          DayCell(day: day, dates: dates, onCommand: onCommand)
        }
      }
    }
    .padding(.horizontal, 14)
    .padding(.top, 6)
    // The footer floats over the bottom.
    .padding(.bottom, LauncherController.footerHeight)
    .frame(maxHeight: .infinity, alignment: .top)
  }
}

private struct DayCell: View {
  let day: Date
  let dates: DateSelection
  let onCommand: (SearchCommand) -> Void

  var body: some View {
    let calendar = dates.calendar
    let picked = dates.isPicked(day)
    let inMonth = calendar.isDate(day, equalTo: dates.month, toGranularity: .month)
    // A range's days between its ends are tinted, its ends filled as a single day is.
    let ends: (start: Date, end: Date)? =
      if case .range(let a, let b) = dates.picked, a != b { (min(a, b), max(a, b)) } else { nil }
    let filled = picked && (ends == nil || day == ends?.start || day == ends?.end)
    Button {
      // The click's own, as it was made.
      let event = NSApp.currentEvent
      let flags = event?.modifierFlags ?? NSEvent.modifierFlags
      let command = flags.contains(.command)
      let shift = flags.contains(.shift)
      // A double-click does what Return does, as a list's row opens. Only that: its first click
      // picked the day, and may have turned the grid to that day's month, under the pointer.
      // Only a mouse event has a click count: a VoiceOver press would raise reading it.
      let isMouse = [.leftMouseDown, .leftMouseUp].contains(event?.type)
      if isMouse, event?.clickCount == 2, !command, !shift { return onCommand(.submit) }
      onCommand(.pickDay(day, command: command, shift: shift))
    } label: {
      // The number alone: Japanese's day format adds 日.
      Text("\(calendar.component(.day, from: day))")
        .font(
          .system(size: 14, weight: filled || calendar.isDateInToday(day) ? .semibold : .regular)
        )
        .foregroundStyle(
          filled
            ? AnyShapeStyle(.white) : inMonth ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary)
        )
        .frame(width: 36, height: 36)
        // Today's dot, white on a picked day's fill.
        .overlay(alignment: .bottom) {
          if calendar.isDateInToday(day) {
            Circle().fill(filled ? Color.white : .accentColor).frame(width: 4, height: 4)
              .padding(.bottom, 4)
          }
        }
        .background(filled ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 9))
        // A gap between the ring and the fill, so it shows on a day picked too.
        .padding(3)
        .overlay {
          if dates.isMarking, day == dates.cursor {
            RoundedRectangle(cornerRadius: 12).strokeBorder(Color.accentColor, lineWidth: 2)
          }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 42)
        .background {
          if picked, let ends {
            // The band runs through the range, from the middle of its first day to its last.
            GeometryReader { proxy in
              Color.accentColor.opacity(0.18)
                .frame(
                  width: day == ends.start || day == ends.end
                    ? proxy.size.width / 2 : proxy.size.width
                )
                .frame(
                  maxWidth: .infinity, alignment: day == ends.start ? .trailing : .leading)
            }
            .padding(.vertical, 4)
          }
        }
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    // The whole date, as the number alone reads the same in either month.
    .accessibilityLabel(day.formatted(date: .complete, time: .omitted))
    .accessibilityAddTraits(picked ? .isSelected : [])
  }
}
