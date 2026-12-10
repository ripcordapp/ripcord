import Foundation
import Testing

@testable import RipcordCore

struct ResultListUpdateTests {
  private func result(_ id: String, title: String? = nil) -> SearchResult {
    SearchResult(
      id: id, title: title ?? id, subtitle: "", keyword: nil, kind: .text, action: .copy(id))
  }

  private func state(
    _ sections: [(String, [String])], selected: String?, settingsVersion: Int = 0,
    startOverRequest: Int = 0
  ) -> ResultListState {
    ResultListState(
      sections: sections.map { SearchSection(title: $0.0, results: $0.1.map { result($0) }) },
      selectedID: selected, settingsVersion: settingsVersion, startOverRequest: startOverRequest)
  }

  private let clips = (0..<20).map { "clip:\($0)" }

  @Test func countsEachTitledSectionsHeaderAsARow() {
    let shown = state([("Pinned", ["a", "b"]), ("", ["c"]), ("Today", ["d"])], selected: nil)
    #expect(["a", "b", "c", "d", "missing", nil].map(shown.row(of:)) == [1, 2, 3, 5, nil, nil])
  }

  @Test func firstOpenDrawsEveryRowAndShowsTheTop() {
    let update = ResultListUpdate(
      from: ResultListState(), to: state([("Today", clips)], selected: "clip:0"))
    #expect(update == ResultListUpdate(reloadsAll: true, scroll: .top))
  }

  @Test func nothingChangedDrawsNothingAndStays() {
    let shown = state([("Today", clips)], selected: "clip:12")
    #expect(ResultListUpdate(from: shown, to: shown) == ResultListUpdate())
  }

  @Test func aRowsChipRightEndTextDotOrSwatchChangingDrawsTheRowsAgain() {
    let shown = state([("", ["a", "b"])], selected: "a")
    for change in [
      \SearchResult.status, \SearchResult.accessory, \SearchResult.dot, \SearchResult.swatch,
      \SearchResult.symbol,
    ] {
      var changed = result("b")
      changed[keyPath: change] = "Installed"
      let next = ResultListState(
        sections: [SearchSection(title: "", results: [result("a"), changed])], selectedID: "a")
      #expect(ResultListUpdate(from: shown, to: next).reloadsAll)
    }
    // A favicon's page, and the words after a section's title (#411).
    var linked = result("b")
    linked.favicon = URL(string: "https://example.com/a")
    let pages = ResultListState(
      sections: [SearchSection(title: "", results: [result("a"), linked])], selectedID: "a")
    #expect(ResultListUpdate(from: shown, to: pages).reloadsAll)
    let counted = { (count: String) in
      ResultListState(
        sections: [SearchSection(title: "Work", results: [self.result("a")], subtitle: count)],
        selectedID: "a")
    }
    #expect(ResultListUpdate(from: counted("3 bookmarks"), to: counted("2 bookmarks")).reloadsAll)
    #expect(!ResultListUpdate(from: counted("3 bookmarks"), to: counted("3 bookmarks")).reloadsAll)
  }

  @Test func aSelectionMovingDrawsItsTwoRowsAndRevealsTheNewOne() {
    let update = ResultListUpdate(
      from: state([("Today", clips)], selected: "clip:12"),
      to: state([("Today", clips)], selected: "clip:13"))
    #expect(update == ResultListUpdate(reloadedRows: [13, 14], scroll: .reveal(14)))
    // Back to the first row: to the top, so its header shows.
    let back = ResultListUpdate(
      from: state([("Today", clips)], selected: "clip:1"),
      to: state([("Today", clips)], selected: "clip:0"))
    #expect(back == ResultListUpdate(reloadedRows: [2, 1], scroll: .top))
  }

  @Test func rowsLandingAboveTheSelectionKeepItInView() {
    // #284: a copy arrives in Clipboard History; the first row and the selection's ID stay.
    let update = ResultListUpdate(
      from: state([("Today", clips)], selected: "clip:12"),
      to: state([("Today", ["clip:0", "new:0", "new:1"] + clips.dropFirst())], selected: "clip:12"))
    #expect(update == ResultListUpdate(reloadsAll: true, scroll: .reveal(15)))
  }

  @Test func rowsLandingAboveASelectionScrolledAwayFromLeaveTheListWhereItIs() {
    // Scrolled down by hand, the selection out of sight; an app scan adds one above it.
    var asked: [Int] = []
    let update = ResultListUpdate(
      from: state([("Today", clips)], selected: "clip:3"),
      to: state([("Today", ["clip:0", "new:0"] + clips.dropFirst())], selected: "clip:3")
    ) { row in
      asked.append(row)
      return false
    }
    #expect(update == ResultListUpdate(reloadsAll: true))
    // Asked about the selection's old row, as the list showed it.
    #expect(asked == [4])
  }

  @Test func whatShowedIsntAskedWhenTheAnswerCantMatter() {
    var asked = 0
    let wasInView: (Int) -> Bool = { _ in
      asked += 1
      return true
    }
    // The selection on the first row, and a start over, scroll to the top without a lookup.
    _ = ResultListUpdate(
      from: state([("Today", clips)], selected: "clip:0"),
      to: state([("Today", ["new:0"] + clips)], selected: "new:0"), wasInView: wasInView)
    _ = ResultListUpdate(
      from: state([("Today", clips)], selected: "clip:5"),
      to: state([("Today", ["new:0"] + clips)], selected: "clip:5", startOverRequest: 1),
      wasInView: wasInView)
    // Nothing changed.
    let shown = state([("Today", clips)], selected: "clip:5")
    _ = ResultListUpdate(from: shown, to: shown, wasInView: wasInView)
    #expect(asked == 0)
  }

  @Test func aClipPinnedUnderAnotherIsRevealedInPinned() {
    let update = ResultListUpdate(
      from: state(
        [("Pinned", ["clip:0"]), ("Today", Array(clips.dropFirst()))], selected: "clip:9"),
      to: state(
        [
          ("Pinned", ["clip:0", "clip:9"]), ("Today", clips.dropFirst().filter { $0 != "clip:9" }),
        ],
        selected: "clip:9"))
    #expect(update == ResultListUpdate(reloadsAll: true, scroll: .reveal(2)))
  }

  @Test func rowsChangingBelowTheSelectionDrawThemButDontScroll() {
    let update = ResultListUpdate(
      from: state([("Today", clips)], selected: "clip:3"),
      to: state([("Today", Array(clips.prefix(10)))], selected: "clip:3"))
    #expect(update == ResultListUpdate(reloadsAll: true))
    // A title changing in place, as a renamed snippet's.
    var renamed = state([("Today", clips)], selected: "clip:3")
    renamed.sections = [
      SearchSection(
        title: "Today",
        results: clips.map { result($0, title: $0 == "clip:5" ? "Renamed" : nil) })
    ]
    #expect(
      ResultListUpdate(from: state([("Today", clips)], selected: "clip:3"), to: renamed)
        == ResultListUpdate(reloadsAll: true))
  }

  @Test func aNewFirstRowUnderTheSelectionGoesToTheTop() {
    // The selection stays on the first row while what's first changes, as the query is typed.
    let update = ResultListUpdate(
      from: state([("Results", ["a", "b"])], selected: "a"),
      to: state([("Results", ["c", "a"])], selected: "c"))
    #expect(update == ResultListUpdate(reloadsAll: true, scroll: .top))
    // The first row replaced while the selection stays further down.
    let below = ResultListUpdate(
      from: state([("Results", ["a", "b", "c"])], selected: "c"),
      to: state([("Results", ["z", "b", "c"])], selected: "c"))
    #expect(below == ResultListUpdate(reloadsAll: true, scroll: .reveal(3)))
  }

  @Test func settingsChangingRebuildsEveryRowAndRevealsTheSelection() {
    let update = ResultListUpdate(
      from: state([("Today", clips)], selected: "clip:12"),
      to: state([("Today", clips)], selected: "clip:12", settingsVersion: 1))
    #expect(update == ResultListUpdate(reloadsAll: true, scroll: .reveal(13)))
  }

  @Test func startingOverGoesToTheTopWhereverTheSelectionIs() {
    let update = ResultListUpdate(
      from: state([("Today", clips)], selected: "clip:12"),
      to: state([("Today", clips)], selected: "clip:12", startOverRequest: 1))
    #expect(update == ResultListUpdate(scroll: .top))
    // With the selection moved too: its rows are drawn, and the top still wins.
    let moved = ResultListUpdate(
      from: state([("Today", clips)], selected: "clip:12"),
      to: state([("Today", clips)], selected: "clip:0", startOverRequest: 1))
    #expect(moved == ResultListUpdate(reloadedRows: [13, 1], scroll: .top))
  }

  @Test func hotkeysOrTheKindChangingDrawEveryRow() {
    let shown = state([("Today", clips)], selected: "clip:0")
    var withHotkey = shown
    withHotkey.hotkeys = ["clip:0": "cmd+k"]
    #expect(ResultListUpdate(from: shown, to: withHotkey) == ResultListUpdate(reloadsAll: true))
    var withoutKind = shown
    withoutKind.showsKind = false
    #expect(ResultListUpdate(from: shown, to: withoutKind) == ResultListUpdate(reloadsAll: true))
  }
}

struct RowWidthsTests {
  /// The narrow list's room for its items, as ResultCell works it out at 300 points.
  private let room: CGFloat = 300 - 32 - 22 - 12 - 12

  @Test func everythingFitsAtItsOwnWidth() {
    let widths = rowWidths(
      [(60, true), (30, false), (40, false), (40, false)], room: room, spacing: 12)
    #expect(widths == [60, 30, 40, 40])
  }

  @Test func aLongerTitleSqueezesTheTagsOutFromTheLastThenTheKeyword() {
    // Title, keyword, then two tags.
    func shown(title: CGFloat) -> [CGFloat?] {
      rowWidths([(title, true), (30, false), (40, false), (40, false)], room: room, spacing: 12)
    }
    #expect(shown(title: 60) == [60, 30, 40, 40])
    #expect(shown(title: 90) == [90, 30, 40, nil])
    #expect(shown(title: 140) == [140, 30, nil, nil])
    #expect(shown(title: 200) == [200, nil, nil, nil])
    // Each is whole or gone: what's left over is never handed out as a sliver.
    for title in stride(from: CGFloat(50), through: 260, by: 1) {
      let widths = shown(title: title)
      #expect(zip(widths.dropFirst(), [30, 40, 40]).allSatisfy { $0 == nil || $0 == $1 })
      // Gone from the last: none is shown after one left out.
      #expect(widths.drop { $0 != nil }.allSatisfy { $0 == nil })
      let used = widths.compactMap { $0 }.reduce(0) { $0 + $1 + 12 }
      #expect(used <= room)
    }
  }

  @Test func aShortTagAfterOneThatDoesntFitIsLeftOutToo() {
    let widths = rowWidths(
      [(100, true), (30, false), (80, false), (20, false)], room: room, spacing: 12)
    #expect(widths == [100, 30, nil, nil])
  }

  @Test func onlyTheTitleFitsAndTruncates() {
    let widths = rowWidths([(500, true), (30, false), (40, false)], room: room, spacing: 12)
    #expect(widths == [room - 12, nil, nil])
  }

  @Test func aPathShrinksFirstAndGoesWhenNoneIsLeft() {
    // Title, keyword, then the path, which truncates.
    func shown(title: CGFloat) -> [CGFloat?] {
      rowWidths([(title, true), (30, false), (300, true)], room: room, spacing: 12)
    }
    #expect(shown(title: 60) == [60, 30, room - 60 - 30 - 36])
    #expect(shown(title: 200) == [200, nil, nil])
    // A subtitle the same: it gives way to the pills before them.
    #expect(
      rowWidths([(60, true), (30, false), (200, true)], room: room, spacing: 12) == [
        60, 30, room - 60 - 30 - 36,
      ])
  }
}

struct RowOpacityTests {
  @Test func aRowFadesOnlyAsItLeavesTheList() {
    // A list 400 tall whose last 52 are under the footer, and rows 38 tall.
    func opacity(top: CGFloat) -> CGFloat {
      rowOpacity(row: top...(top + 38), visible: 0...400, covered: 52)
    }
    // In full at the top's edge, where a row moved up to lands, and resting on the footer's.
    #expect(opacity(top: 0) == 1)
    #expect(opacity(top: 310) == 1)
    // Gone once half of it is past the top.
    #expect(opacity(top: -9.5) == 0.5)
    #expect(opacity(top: -19) == 0)
    #expect(opacity(top: -38) == 0)
    // Under the footer, fainter the further in, and gone as its end reaches the list's.
    #expect(opacity(top: 323) == 0.75)
    #expect(opacity(top: 336) == 0.5)
    #expect(opacity(top: 362) == 0)
    #expect(opacity(top: 400) == 0)
    // With nothing over the list's end, a row there stays as it is.
    #expect(rowOpacity(row: 380...418, visible: 0...400, covered: 0) == 1)
  }
}
