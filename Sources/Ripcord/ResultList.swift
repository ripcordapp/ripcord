import AppKit
import RipcordCore
import SwiftUI

/// The panel's result list, in AppKit: SwiftUI redrew every row each time the panel was ordered
/// in, about 12 ms of each open (#220). Rows look as SwiftUI drew them, sizes from `Metrics`.
struct ResultList: NSViewRepresentable {
  /// Its sections are read in updateNSView: as a property SwiftUI would compare them, every app
  /// and command, on each open.
  let model: LauncherModel
  let selectedID: String?
  let hotkeys: [String: String]
  /// Off in Clipboard History, whose narrow list has no room for it.
  let showsKind: Bool
  let settingsVersion: Int
  let startOverRequest: Int
  /// Under the Store's details, whose own row the model holds meanwhile: the list is left as it
  /// is, rows and scroll, for going back to (#394).
  var isCovered = false
  let onActivate: (String) -> Void

  func makeCoordinator() -> Coordinator { Coordinator() }

  func makeNSView(context: Context) -> NSScrollView {
    let table = NSTableView()
    table.headerView = nil
    table.style = .plain
    table.backgroundColor = .clear
    table.intercellSpacing = .zero
    table.selectionHighlightStyle = .none
    // A click mustn't take the keys from the search field.
    table.refusesFirstResponder = true
    table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
    let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("row"))
    column.resizingMask = .autoresizingMask
    table.addTableColumn(column)
    table.dataSource = context.coordinator
    table.delegate = context.coordinator
    table.target = context.coordinator
    table.action = #selector(Coordinator.click(_:))
    let scroll = ThinScrollView()
    scroll.documentView = table
    scroll.drawsBackground = false
    scroll.automaticallyAdjustsContentInsets = false
    // A margin, so a row scrolled to stops above the floating footer, not under it.
    scroll.contentInsets = NSEdgeInsets(
      top: 0, left: 0, bottom: LauncherController.footerHeight, right: 0)
    scroll.onScroll = { [weak table] in table?.fadeRowsAtEdges() }
    return scroll
  }

  func updateNSView(_ scroll: NSScrollView, context: Context) {
    guard !isCovered, let table = scroll.documentView as? NSTableView else { return }
    let list = context.coordinator
    list.onActivate = onActivate
    let shown = ResultListState(
      sections: model.sections, selectedID: selectedID, hotkeys: hotkeys, showsKind: showsKind,
      settingsVersion: settingsVersion, startOverRequest: startOverRequest)
    RowIcon.forget(unless: settingsVersion)
    // Before the reload, while the rect is still the old row's.
    let update = ResultListUpdate(from: list.shown, to: shown) { row in
      table.visibleRect.intersects(table.rect(ofRow: row))
    }
    list.shown = shown
    if update.reloadsAll {
      list.rows = shown.sections.flatMap { section in
        (section.title.isEmpty ? [] : [Row.header(section.title, section.subtitle)])
          + section.results.map(Row.result)
      }
      table.reloadData()
    } else if !update.reloadedRows.isEmpty {
      table.reloadData(forRowIndexes: IndexSet(update.reloadedRows), columnIndexes: [0])
    }
    switch update.scroll {
    case .none: break
    case .top: table.jump(to: 0)
    case .reveal(let row): table.reveal(row: row)
    }
    table.fadeRowsAtEdges()
  }

  enum Row {
    case header(String, String)
    case result(SearchResult)
  }

  @MainActor
  final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    /// What the rows were drawn from.
    var shown = ResultListState()
    var rows: [Row] = []
    var onActivate: (String) -> Void = { _ in }

    @objc func click(_ table: NSTableView) {
      guard rows.indices.contains(table.clickedRow),
        case .result(let result) = rows[table.clickedRow],
        // Faded out at an edge, it isn't there to click.
        table.rowView(atRow: table.clickedRow, makeIfNecessary: false)?.alphaValue != 0
      else { return }
      onActivate(result.id)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    /// A row made as the list scrolls or is drawn again comes in already faded.
    func tableView(_ tableView: NSTableView, didAdd rowView: NSTableRowView, forRow row: Int) {
      tableView.fade(rowView, at: row)
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
      switch rows[row] {
      case .header: HeaderCell.height
      case .result(let result) where result.kind == .calculator: CalculatorCell.height
      case .result: LauncherController.rowHeight
      }
    }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
      switch rows[row] {
      case .header(let title, let subtitle):
        let cell = tableView.reuse(HeaderCell.self)
        cell.title.show(title, size: Metrics.sectionFontSize, weight: .medium)
        cell.subtitle.show(subtitle, size: Metrics.sectionFontSize, color: Ink.tertiary)
        // Left out of VoiceOver too when a section has none, as nearly all have.
        cell.subtitle.isHidden = subtitle.isEmpty
        cell.needsLayout = true
        return cell
      case .result(let result) where result.kind == .calculator:
        let cell = tableView.reuse(CalculatorCell.self)
        cell.show(result, isSelected: result.id == shown.selectedID)
        return cell
      case .result(let result):
        let cell = tableView.reuse(ResultCell.self)
        cell.show(
          result, isSelected: result.id == shown.selectedID,
          hotkey: result.itemKey.flatMap { shown.hotkeys[$0] }, showsKind: shown.showsKind)
        return cell
      }
    }
  }
}

extension NSTableView {
  /// Scrolls just enough to show the row, as SwiftUI's scrollTo did.
  fileprivate func reveal(row: Int) {
    guard let scroll = enclosingScrollView else { return }
    let clip = scroll.contentView.bounds
    let shown = clip.height - scroll.contentInsets.bottom
    let wanted = rect(ofRow: row)
    if wanted.minY < clip.minY {
      jump(to: wanted.minY)
    } else if wanted.maxY > clip.minY + shown {
      jump(to: wanted.maxY - shown)
    }
  }

  /// Rows fade as they leave at the top and go under the floating footer, as Raycast's do. Each
  /// by its own opacity rather than one mask over the list: a mask draws the rows off screen
  /// first, where their text no longer blends into the glass and comes out lighter.
  fileprivate func fadeRowsAtEdges() {
    enumerateAvailableRowViews { rowView, row in fade(rowView, at: row) }
  }

  fileprivate func fade(_ rowView: NSTableRowView, at row: Int) {
    guard let scroll = enclosingScrollView else { return }
    let clip = scroll.contentView.bounds
    let frame = rect(ofRow: row)
    // Each of the row's views by that opacity, not the row drawn off screen and then faded:
    // there too its text stops blending into the glass, and turns lighter as the fade starts.
    rowView.wantsLayer = true
    rowView.layer?.allowsGroupOpacity = false
    rowView.alphaValue = rowOpacity(
      row: frame.minY...frame.maxY, visible: clip.minY...clip.maxY,
      covered: scroll.contentInsets.bottom)
  }

  /// Scrolls at once: scrollRowToVisible and scroll(_:) animate, which SwiftUI's scrollTo
  /// didn't, laying out the rows on every frame.
  fileprivate func jump(to top: CGFloat) {
    guard let scroll = enclosingScrollView, scroll.contentView.bounds.minY != top else { return }
    scroll.contentView.setBoundsOrigin(NSPoint(x: 0, y: top))
    scroll.reflectScrolledClipView(scroll.contentView)
  }

  /// A cell of this kind scrolled out of view, or a new one.
  fileprivate func reuse<Cell: NSView>(_ kind: Cell.Type) -> Cell {
    let id = NSUserInterfaceItemIdentifier(String(describing: kind))
    if let cell = makeView(withIdentifier: id, owner: nil) as? Cell { return cell }
    let cell = Cell()
    cell.identifier = id
    return cell
  }
}

/// A section's title over its rows.
private final class HeaderCell: NSView {
  let title = TextLine()
  /// After the title, as Raycast's count of a group's bookmarks.
  let subtitle = TextLine()
  static let font = NSFont.systemFont(ofSize: Metrics.sectionFontSize, weight: .medium)
  /// Over the rows' icons, as far from the row above and the row below as Raycast's.
  static let height = 12 + TextLine.lineHeight(font) + 7

  override init(frame: NSRect) {
    super.init(frame: frame)
    addSubview(title)
    addSubview(subtitle)
  }

  required init?(coder: NSCoder) { nil }

  override var isFlipped: Bool { true }

  override func layout() {
    super.layout()
    let height = TextLine.lineHeight(Self.font)
    let width = min(title.naturalWidth, bounds.width - 32)
    title.frame = NSRect(x: 16, y: 12, width: width, height: height)
    // As far from the title as Raycast's count is from its group's name.
    let x = 16 + width + 12
    subtitle.frame = NSRect(x: x, y: 12, width: max(0, bounds.width - 16 - x), height: height)
  }
}

/// Raycast's calculation card, left in SwiftUI: it's one row.
private final class CalculatorCell: NSView {
  static let height: CGFloat = 124
  private var card: PassThroughHostingView<CalculatorCard>?

  func show(_ result: SearchResult, isSelected: Bool) {
    let shown = CalculatorCard(result: result, isSelected: isSelected)
    if let card {
      card.rootView = shown
    } else {
      let card = PassThroughHostingView(rootView: shown)
      addSubview(card)
      self.card = card
    }
  }

  override func layout() {
    super.layout()
    card?.frame = bounds.insetBy(dx: 8, dy: 0)
  }
}

/// A result's row: its icon, title and what goes with it, as Raycast lays them out.
private final class ResultCell: NSView {
  private let iconSlot = IconSlot()
  private let icon = NSImageView()
  /// For an icon that arrives later, a favicon or a copied image, which SwiftUI redraws.
  private var liveIcon: PassThroughHostingView<RowIconView>?
  private let title = TextLine()
  /// The title's matched letters, over it: SwiftUI's accent color isn't blended as its text is.
  private let titleAccent = TextLine(vibrant: false)
  private let subtitle = TextLine()
  private let keyword = TextLine()
  private var keycaps: PassThroughHostingView<KeycapRow>?
  private var tags: [TextLine] = []
  /// Beside the title of one of the Store's own extensions: a rosette, where another's row ends
  /// in its author's name.
  private let official: NSImageView = {
    let view = NSImageView()
    view.image = Tabler.image("checkmark.seal.fill", size: ResultCell.officialSide)
    view.contentTintColor = .systemBlue
    view.setAccessibilityLabel("Official")
    view.isHidden = true
    return view
  }()
  private static let officialSide: CGFloat = 15
  private static let officialGap: CGFloat = 5
  /// A state, as a Store row's Installed: outlined, where the tags are filled.
  private let status: TextLine = {
    let line = TextLine()
    line.pill = (fill: .clear, radius: nil)
    line.outline = .systemGreen
    return line
  }()
  /// The kind, or an extension row's accessory, as a folder's path.
  private let trailing = TextLine()
  /// Raycast's Draft label is green, a color SwiftUI doesn't blend.
  private let draft = TextLine(vibrant: false)
  private var pathShown = false
  /// The lines the result has, in the order they get room: layout hides the ones left out.
  private var lines: [TextLine] = []
  private var isSelected = false
  private var result: SearchResult?

  override init(frame: NSRect) {
    super.init(frame: frame)
    // Larger than its 22-point slot, as app icons draw past theirs; see RowIcon.
    icon.frame = NSRect(x: -3, y: -3, width: 28, height: 28)
    icon.imageScaling = .scaleNone
    icon.setAccessibilityElement(false)
    iconSlot.addSubview(icon)
    keyword.pill = (fill: Ink.quaternary, radius: 6)
    // Read as the title, once.
    titleAccent.setAccessibilityElement(false)
    for view in [
      iconSlot, title, titleAccent, official, subtitle, keyword, status, trailing, draft,
    ] {
      addSubview(view)
    }
  }

  required init?(coder: NSCoder) { nil }

  override var isFlipped: Bool { true }

  func show(_ result: SearchResult, isSelected: Bool, hotkey: String?, showsKind: Bool) {
    self.isSelected = isSelected
    self.result = result
    needsDisplay = true
    needsLayout = true

    if let image = RowIcon.image(for: result, in: self) {
      icon.image = image
      liveIcon?.isHidden = true
    } else if let liveIcon {
      liveIcon.rootView = RowIconView(result: result)
      liveIcon.isHidden = false
      icon.image = nil
    } else {
      let live = PassThroughHostingView(rootView: RowIconView(result: result))
      live.setAccessibilityElement(false)
      live.frame = NSRect(x: 0, y: 0, width: Metrics.rowIconSize, height: Metrics.rowIconSize)
      iconSlot.addSubview(live)
      liveIcon = live
      icon.image = nil
    }

    // The letters the query matched in the accent color, as dupin colors them.
    title.show(
      result.title, size: Metrics.rowTitleFontSize, color: Ink.primary, matched: result.matched,
      matchedColor: .clear)
    titleAccent.show(
      result.title, size: Metrics.rowTitleFontSize, color: .clear, matched: result.matched,
      matchedColor: .controlAccentColor)
    titleAccent.isHidden = result.matched.isEmpty
    subtitle.isHidden = result.subtitle.isEmpty
    subtitle.show(result.subtitle, size: Metrics.rowSubtitleFontSize)
    keyword.isHidden = result.keyword == nil
    keyword.show(result.keyword ?? "", size: Metrics.rowKeywordFontSize)

    // Shown after the alias while the row is selected, as Raycast does.
    let caps = isSelected ? hotkey.flatMap(Hotkey.init)?.keycaps : nil
    if let caps {
      if let keycaps {
        keycaps.rootView = KeycapRow(keycaps: caps)
      } else {
        let view = PassThroughHostingView(rootView: KeycapRow(keycaps: caps))
        addSubview(view)
        keycaps = view
      }
    }
    keycaps?.isHidden = caps == nil

    while tags.count < result.tags.count {
      let tag = TextLine()
      tag.pill = (fill: Ink.quaternary, radius: nil)
      addSubview(tag)
      tags.append(tag)
    }
    for (index, tag) in tags.enumerated() {
      tag.isHidden = index >= result.tags.count
      tag.show(
        tag.isHidden ? "" : result.tags[index], size: Metrics.rowTagFontSize,
        color: Ink.secondary)
    }
    official.isHidden = !result.isOfficial
    status.isHidden = result.status == nil
    status.show(result.status ?? "", size: Metrics.rowTagFontSize, color: .systemGreen)

    pathShown = result.accessory != nil
    trailing.isHidden = !pathShown && (!showsKind || result.kind == .draft)
    if pathShown {
      trailing.show(
        result.accessory ?? "", size: Metrics.rowPathFontSize, truncating: .byTruncatingHead)
    } else {
      trailing.show(result.kind.label, size: Metrics.rowKindFontSize)
    }
    draft.isHidden = !showsKind || result.kind != .draft
    draft.show(result.kind.label, size: Metrics.rowKindFontSize, color: .systemGreen)
    // Layout may have left it out last time.
    title.isHidden = false
    // The title first, as its layoutPriority gave it in SwiftUI; then the pills and the kind; the
    // subtitle and an accessory's path last, so they shrink first.
    lines =
      ([title, keyword, status] + tags + [draft, trailing, subtitle])
      .filter { !$0.isHidden }
  }

  /// Icons drawn for Light are drawn again for Dark.
  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    redrawIcon()
  }

  /// A cell is filled before it's in the panel, so its icon is drawn again at the screen's scale.
  override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    redrawIcon()
  }

  private func redrawIcon() {
    if let result, let image = RowIcon.image(for: result, in: self) { icon.image = image }
  }

  /// As SwiftUI's HStack with 12 between items and a Spacer of at least 12 before the right
  /// side: the title keeps its width ahead of the subtitle or path, which shrink first. A pill or
  /// the kind that doesn't fit whole is left out with its gap, rather than drawn as a sliver.
  override func layout() {
    super.layout()
    let spacing: CGFloat = 12
    let keycapsWidth = keycaps.flatMap { $0.isHidden ? nil : $0.fittingSize.width }
    let officialWidth = official.isHidden ? 0 : Self.officialSide + Self.officialGap
    let widths = rowWidths(
      lines.map {
        ($0.naturalWidth, [title, subtitle].contains($0) || $0 === trailing && pathShown)
      },
      // Inside the row's own padding and the list's, after the icon, the keycaps and the Spacer.
      room: bounds.width - 32 - Metrics.rowIconSize - spacing
        - (keycapsWidth.map { $0 + spacing } ?? 0) - 12 - officialWidth,
      spacing: spacing)
    // Left out by width, not hidden, so VoiceOver still reads a row's tags and keyword.
    for (line, width) in zip(lines, widths) where width == nil { line.frame = .zero }
    func width(_ line: TextLine) -> CGFloat? {
      lines.firstIndex(of: line).flatMap { widths[$0] }
    }

    var x: CGFloat = 16
    place(iconSlot, x: x, width: Metrics.rowIconSize)
    x += Metrics.rowIconSize + spacing
    for line in [title, subtitle, keyword] {
      guard let width = width(line) else { continue }
      place(line, x: x, width: width)
      x += width + spacing
      if line === title, !official.isHidden {
        // Close to the title it marks, nearer than the subtitle is.
        place(official, x: x - spacing + Self.officialGap, width: Self.officialSide)
        x += officialWidth
      }
    }
    if let keycaps, let keycapsWidth { place(keycaps, x: x, width: keycapsWidth) }
    titleAccent.frame = title.frame
    x = bounds.width - 16
    for line in ([status] + tags + [trailing, draft]).reversed() {
      guard let width = width(line) else { continue }
      x -= width
      place(line, x: x, width: width)
      x -= spacing
    }
  }

  /// Centered on the row, on whole pixels, as SwiftUI places them.
  private func place(_ view: NSView, x: CGFloat, width: CGFloat) {
    let height =
      view === iconSlot
      ? Metrics.rowIconSize
      : view === official
        ? Self.officialSide : (view as? TextLine)?.naturalHeight ?? view.fittingSize.height
    view.frame = backingAlignedRect(
      NSRect(x: x, y: (bounds.height - height) / 2, width: width, height: height),
      options: .alignAllEdgesNearest)
  }

  override func draw(_ dirtyRect: NSRect) {
    guard isSelected else { return }
    // 0.12 darkens the background as much as Raycast's selected row does.
    NSColor(Color.primary.opacity(0.12)).setFill()
    NSBezierPath(roundedRect: bounds.insetBy(dx: 8, dy: 0), xRadius: 10, yRadius: 10).fill()
  }
}

/// A row's icon, left out of accessibility, so a row reads as its text without an unlabeled image.
private final class IconSlot: NSView {
  override func accessibilityChildren() -> [Any]? { nil }
}

/// SwiftUI in a row, leaving clicks to the table, which activates the row.
private final class PassThroughHostingView<Content: View>: NSHostingView<Content> {
  override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// A selected row's hotkey, as keycaps.
private struct KeycapRow: View {
  let keycaps: [String]

  var body: some View {
    HStack(spacing: 3) {
      ForEach(Array(keycaps.enumerated()), id: \.offset) { Keycap($0.element) }
    }
  }
}

/// A row's icon as SwiftUI places it: drawn at 24 and scaled to the row's 22-point slot.
private struct RowIconView: View {
  let result: SearchResult

  var body: some View {
    ResultIcon(result: result)
      .scaleEffect(Metrics.rowIconSize / 24)
      .frame(width: Metrics.rowIconSize, height: Metrics.rowIconSize)
      // The row reads as its text; an icon has nothing to add.
      .accessibilityHidden(true)
  }
}

/// Rows' icons drawn once by SwiftUI and kept as images, so opening the panel draws no SwiftUI
/// for them.
@MainActor
private enum RowIcon {
  private static let cache = NSCache<NSString, NSImage>()
  /// Kept here, not by the list: SearchView makes a new one as it moves between commands.
  private static var settingsVersion: Int?

  /// Nil for an icon that arrives later, a favicon or a copied image: an image of it now would
  /// keep the placeholder. Nil for a snippet's too, a secondary glyph that only SwiftUI blends
  /// into the glass as it does in the list.
  static func image(for result: SearchResult, in view: NSView) -> NSImage? {
    switch result.action {
    case .open where result.kind == .quicklink: return nil
    case .clip where result.kind == .text && ClipType.isLink(result.title): return nil
    case .clip where result.kind != .file && result.thumbnail != nil: return nil
    case .snippet: return nil
    case _ where result.favicon != nil: return nil
    default: break
    }
    let dark = view.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    let scale = view.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
    // Everything ResultIcon draws from, so a changed icon is drawn again.
    let key =
      "\(dark) \(scale) \(result.id) \(result.kind) \(result.action) \(result.title) \(result.symbol ?? "") \(result.thumbnail?.path ?? "")"
      as NSString
    if let image = cache.object(forKey: key) { return image }
    // 28 points, as app icons draw 3 points past the 22-point slot on each side.
    let renderer = ImageRenderer(
      content: RowIconView(result: result).frame(width: 28, height: 28)
        .environment(\.colorScheme, dark ? .dark : .light))
    renderer.scale = scale
    guard let image = renderer.nsImage else { return nil }
    cache.setObject(image, forKey: key)
    return image
  }

  /// A snippet edited in place keeps its row's ID; see LauncherModel.settingsVersion.
  static func forget(unless version: Int) {
    guard version != settingsVersion else { return }
    settingsVersion = version
    cache.removeAllObjects()
  }
}

/// SwiftUI's text colors on the glass, which it blends as vibrancy does: AppKit's own label
/// colors come out darker there.
private enum Ink {
  static let primary = ink(alpha: 1, dark: 1)
  static let secondary = ink(alpha: 0.4, dark: 0.302)
  static let tertiary = ink(alpha: 0.26, dark: 0.2)
  static let quaternary = ink(alpha: 0.078, dark: 0.078)
  /// Black in Light, white in Dark, at these opacities, as measured against SwiftUI's rows.
  private static func ink(alpha light: CGFloat, dark: CGFloat) -> NSColor {
    NSColor(name: nil) {
      $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        ? NSColor(white: 1, alpha: dark) : NSColor(white: 0, alpha: light)
    }
  }
}

/// One line of text, drawn without NSTextField's inset, so it lines up as SwiftUI's Text does;
/// with `pill`, on a rounded fill as a keyword or a tag.
private final class TextLine: NSView {
  /// Blended into the glass, as SwiftUI blends its text and fills.
  private let isVibrant: Bool
  private var text = NSAttributedString()
  private var font = NSFont.systemFont(ofSize: 13)
  /// A nil radius is a capsule.
  var pill: (fill: NSColor, radius: CGFloat?)?
  /// The pill as a line in this color and no fill: a state, apart from the filled tags.
  var outline: NSColor?
  private static let pillPadding = NSSize(width: 7, height: 2)

  init(vibrant: Bool = true) {
    isVibrant = vibrant
    super.init(frame: .zero)
    setAccessibilityElement(true)
    setAccessibilityRole(.staticText)
  }

  required init?(coder: NSCoder) { nil }

  /// As tall as SwiftUI makes a line: it draws text with the same string drawing.
  static func lineHeight(_ font: NSFont) -> CGFloat {
    NSAttributedString(string: " ", attributes: [.font: font]).size().height
  }

  func show(
    _ string: String, size: CGFloat, weight: NSFont.Weight = .regular,
    color: NSColor = Ink.secondary, truncating: NSLineBreakMode = .byTruncatingTail,
    matched: [Int] = [], matchedColor: NSColor = .controlAccentColor
  ) {
    font = .systemFont(ofSize: size, weight: weight)
    let paragraph = NSMutableParagraphStyle()
    paragraph.lineBreakMode = truncating
    let shown = NSMutableAttributedString(
      string: string,
      attributes: [.font: font, .foregroundColor: color, .paragraphStyle: paragraph])
    for offset in matched {
      guard
        let start = string.index(string.startIndex, offsetBy: offset, limitedBy: string.endIndex),
        start < string.endIndex
      else { continue }
      shown.addAttribute(
        .foregroundColor, value: matchedColor,
        range: NSRange(start..<string.index(after: start), in: string))
    }
    text = shown
    setAccessibilityValue(string)
    needsDisplay = true
  }

  /// Rounded up to whole pixels, as SwiftUI sizes its Text.
  var naturalWidth: CGFloat {
    let scale = window?.backingScaleFactor ?? 2
    return ceil(text.size().width * scale) / scale + (pill == nil ? 0 : Self.pillPadding.width * 2)
  }

  var naturalHeight: CGFloat {
    Self.lineHeight(font) + (pill == nil ? 0 : Self.pillPadding.height * 2)
  }

  override var isFlipped: Bool { true }
  override var allowsVibrancy: Bool { isVibrant }

  override func draw(_ dirtyRect: NSRect) {
    // Left out of a narrow row: a zero frame, kept for VoiceOver, draws nothing.
    guard bounds.width > 0 else { return }
    var box = bounds
    if let pill {
      let radius = pill.radius ?? bounds.height / 2
      if let outline {
        outline.setStroke()
        NSBezierPath(
          roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: radius, yRadius: radius
        ).stroke()
      } else {
        pill.fill.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
      }
      box = bounds.insetBy(dx: Self.pillPadding.width, dy: Self.pillPadding.height)
    }
    text.draw(with: box, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
  }

}
