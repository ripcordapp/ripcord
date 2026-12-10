import Foundation

/// What the panel's result list is handed each time SwiftUI updates it.
public struct ResultListState: Sendable {
  public var sections: [SearchSection]
  public var selectedID: String?
  public var hotkeys: [String: String]
  public var showsKind: Bool
  public var settingsVersion: Int
  public var startOverRequest: Int

  public init(
    sections: [SearchSection] = [], selectedID: String? = nil, hotkeys: [String: String] = [:],
    showsKind: Bool = true, settingsVersion: Int = 0, startOverRequest: Int = 0
  ) {
    self.sections = sections
    self.selectedID = selectedID
    self.hotkeys = hotkeys
    self.showsKind = showsKind
    self.settingsVersion = settingsVersion
    self.startOverRequest = startOverRequest
  }

  var firstID: String? { sections.first?.results.first?.id }

  /// The result's row in the list, where a titled section's header takes a row of its own.
  public func row(of id: String?) -> Int? {
    guard let id else { return nil }
    var row = 0
    for section in sections {
      if !section.title.isEmpty { row += 1 }
      if let index = section.results.firstIndex(where: { $0.id == id }) { return row + index }
      row += section.results.count
    }
    return nil
  }
}

/// What the result list draws again and where it scrolls, from what it was handed before and now.
public struct ResultListUpdate: Equatable, Sendable {
  public enum Scroll: Equatable, Sendable {
    case none
    /// To the very top, so the header over the first row shows too, as Raycast's Favorites does.
    case top
    /// Just enough to show this row.
    case reveal(Int)
  }

  /// Every row drawn again.
  public var reloadsAll = false
  /// Otherwise only these, the selection's old row and its new one.
  public var reloadedRows: [Int] = []
  public var scroll = Scroll.none

  public init(reloadsAll: Bool = false, reloadedRows: [Int] = [], scroll: Scroll = .none) {
    self.reloadsAll = reloadsAll
    self.reloadedRows = reloadedRows
    self.scroll = scroll
  }

  /// Opening and hiding both search "" again, so unchanged rows aren't drawn again; rows are
  /// looked up only when something changed. `wasInView` says whether an old row showed: rows
  /// landing above the selection keep it in view only if it was, so a list scrolled away from
  /// its selection stays where it was.
  public init(
    from old: ResultListState, to new: ResultListState,
    wasInView: (Int) -> Bool = { _ in true }
  ) {
    let rebuilt = new.settingsVersion != old.settingsVersion
    reloadsAll =
      rebuilt || new.hotkeys != old.hotkeys || new.showsKind != old.showsKind
      || !old.sections.drawsSame(as: new.sections)
    let selectionMoved = new.selectedID != old.selectedID
    if new.startOverRequest != old.startOverRequest {
      scroll = .top
    }
    guard reloadsAll || selectionMoved else { return }
    if !reloadsAll {
      // The same rows, so the old selection's row is found in the new ones.
      reloadedRows = [new.row(of: old.selectedID), new.row(of: new.selectedID)].compactMap { $0 }
    }
    guard scroll == .none else { return }
    let changed = selectionMoved || rebuilt || new.firstID != old.firstID
    if new.selectedID == new.firstID {
      if changed { scroll = .top }
      return
    }
    // Looked up only past the cases above, as typing reloads every row.
    let row = new.row(of: new.selectedID)
    let oldRow = old.row(of: old.selectedID)
    // Rows landed above the selection, or it moved to another section (#284), while it showed.
    let shifted = row != oldRow && oldRow.map(wasInView) == true
    guard changed || shifted, let row else { return }
    scroll = .reveal(row)
  }
}

extension [SearchSection] {
  /// Drawn the same, compared without the rows' actions: comparing their URLs took milliseconds
  /// of each open, as every app is listed. A row's action changes only with its ID.
  fileprivate func drawsSame(as other: [SearchSection]) -> Bool {
    count == other.count
      && zip(self, other).allSatisfy { mine, theirs in
        mine.title == theirs.title && mine.subtitle == theirs.subtitle
          && mine.results.count == theirs.results.count
          && zip(mine.results, theirs.results).allSatisfy { a, b in
            a.id == b.id && a.title == b.title && a.subtitle == b.subtitle
              && a.keyword == b.keyword && a.kind == b.kind && a.symbol == b.symbol
              && a.tags == b.tags && a.matched == b.matched && a.thumbnail == b.thumbnail
              && a.itemKey == b.itemKey && a.status == b.status
              && a.accessory == b.accessory && a.dot == b.dot && a.swatch == b.swatch
              && a.favicon == b.favicon
          }
      }
  }
}

/// How a result row shares its width out (#285). `items` come in the order they get room, each
/// costing its width and `spacing`. Text that truncates takes what's left, up to its own width; a
/// pill or a label is whole or left out, and once one is, so is every later one, so tags drop
/// from the last. A nil width is left out with its gap, so no blank space stays.
public func rowWidths(
  _ items: [(natural: CGFloat, truncates: Bool)], room: CGFloat, spacing: CGFloat
) -> [CGFloat?] {
  var room = room
  var full = false
  return items.map { item in
    let width =
      item.truncates
      ? min(item.natural, room - spacing)
      : !full && item.natural + spacing <= room ? item.natural : 0
    guard width > 0 else {
      full = full || !item.truncates
      return nil
    }
    room -= width + spacing
    return width
  }
}

/// How opaque a list's row is drawn, so rows fade as they leave rather than end at a cut, as
/// Raycast's do: at the top until half of the row is past the edge, and at the bottom from where
/// its end goes under what covers the list's last `covered` points (the floating footer) until
/// it reaches the list's own end. Gone before an edge cuts into what the row shows, and sooner
/// than by how much of it is hidden: text blended into the glass stays as dark until the row is
/// well under three quarters opaque. A row in full view stays as it is. Both ranges run down one
/// axis.
public func rowOpacity(
  row: ClosedRange<CGFloat>, visible: ClosedRange<CGFloat>, covered: CGFloat
) -> CGFloat {
  let height = row.upperBound - row.lowerBound
  guard height > 0 else { return 1 }
  let above = (visible.lowerBound - row.lowerBound) / (height / 2)
  let below = covered > 0 ? (row.upperBound - (visible.upperBound - covered)) / covered : 0
  return 1 - min(max(above, below, 0), 1)
}
