import Carbon.HIToolbox
import Testing

@testable import RipcordCore

@Suite struct DoubleTapTests {
  let shift = UInt32(shiftKey)
  let cmd = UInt32(cmdKey)

  /// Taps `modifier` on `side` down at `start` and up 0.1 s later; the modifier of the double
  /// tap the release completed.
  func tap(
    _ detector: inout DoubleTapDetector, _ modifier: UInt32, _ side: Hotkey.Side? = nil,
    at start: Double
  ) -> UInt32? {
    sidedTap(&detector, modifier, side, at: start)?.modifiers
  }

  func sidedTap(
    _ detector: inout DoubleTapDetector, _ modifier: UInt32, _ side: Hotkey.Side?,
    at start: Double
  ) -> Hotkey? {
    _ = detector.modifiersChanged(to: modifier, side: side, at: start)
    return detector.modifiersChanged(to: 0, side: side, at: start + 0.1)
  }

  @Test func twoTapsOnOneSideKeepIt() {
    var detector = DoubleTapDetector()
    _ = sidedTap(&detector, shift, .right, at: 0)
    #expect(sidedTap(&detector, shift, .right, at: 0.3) == Hotkey(doubleTap: shift, side: .right))
  }

  @Test func tapsOnBothSidesTakeEither() {
    var detector = DoubleTapDetector()
    _ = sidedTap(&detector, shift, .left, at: 0)
    #expect(sidedTap(&detector, shift, .right, at: 0.3) == Hotkey(doubleTap: shift))
  }

  @Test func aStrayTapOnTheOtherSideDoesntSwallowTheNextPair() {
    var detector = DoubleTapDetector()
    _ = sidedTap(&detector, shift, .left, at: 0)
    _ = sidedTap(&detector, shift, .right, at: 0.3)
    #expect(sidedTap(&detector, shift, .right, at: 0.6) == Hotkey(doubleTap: shift, side: .right))
  }

  @Test func leftAndRightRolledTogetherAreTwoTaps() {
    var detector = DoubleTapDetector()
    // Right twice, then left and right typed fast: right comes down before left is up.
    _ = sidedTap(&detector, shift, .right, at: 0)
    #expect(sidedTap(&detector, shift, .right, at: 0.2) == Hotkey(doubleTap: shift, side: .right))
    #expect(detector.modifiersChanged(to: shift, side: .left, at: 0.4) == nil)
    #expect(detector.modifiersChanged(to: shift, side: .right, at: 0.45) == nil)
    #expect(detector.modifiersChanged(to: shift, side: .left, at: 0.5) == nil)
    #expect(detector.modifiersChanged(to: 0, side: .right, at: 0.55) == Hotkey(doubleTap: shift))
  }

  @Test func capsLockWhileAModifierIsHeldIsNoSecondSide() {
    var detector = DoubleTapDetector()
    _ = tap(&detector, shift, .left, at: 0)
    _ = detector.modifiersChanged(to: shift, side: .left, at: 0.2)
    #expect(detector.modifiersChanged(to: shift, side: nil, at: 0.25) == nil)
    #expect(
      detector.modifiersChanged(to: 0, side: .left, at: 0.3)
        == Hotkey(doubleTap: shift, side: .left))
  }

  @Test func twoQuickTapsFireOnTheSecondRelease() {
    var detector = DoubleTapDetector()
    #expect(tap(&detector, shift, at: 0) == nil)
    #expect(tap(&detector, shift, at: 0.3) == shift)
    // A third tap starts over rather than firing again.
    #expect(tap(&detector, shift, at: 0.6) == nil)
  }

  @Test func aSlowSecondTapIsNot() {
    var detector = DoubleTapDetector()
    _ = tap(&detector, shift, at: 0)
    #expect(tap(&detector, shift, at: 1.0) == nil)
  }

  @Test func aHeldModifierIsNotATap() {
    var detector = DoubleTapDetector()
    _ = detector.modifiersChanged(to: shift, at: 0)
    _ = detector.modifiersChanged(to: 0, at: 0.8)
    #expect(tap(&detector, shift, at: 0.9) == nil)
  }

  @Test func aKeyBetweenTheTapsCancels() {
    var detector = DoubleTapDetector()
    _ = tap(&detector, shift, at: 0)
    // ⇧⌘K right after a ⇧ tap stays a chord.
    _ = detector.modifiersChanged(to: shift, at: 0.2)
    detector.keyPressed()
    #expect(detector.modifiersChanged(to: 0, at: 0.3) == nil)
  }

  @Test func clicksWithTheModifierAreNotTaps() {
    var detector = DoubleTapDetector()
    // ⌘-click twice quickly.
    for start in [0.0, 0.3] {
      _ = detector.modifiersChanged(to: cmd, at: start)
      detector.keyPressed()
      #expect(detector.modifiersChanged(to: 0, at: start + 0.1) == nil)
    }
  }

  @Test func anotherModifierJoiningIsAChord() {
    var detector = DoubleTapDetector()
    _ = tap(&detector, shift, at: 0)
    _ = detector.modifiersChanged(to: shift, at: 0.2)
    _ = detector.modifiersChanged(to: shift | cmd, at: 0.25)
    _ = detector.modifiersChanged(to: shift, at: 0.3)
    #expect(detector.modifiersChanged(to: 0, at: 0.35) == nil)
  }

  @Test func twoDifferentModifiersAreNotADoubleTap() {
    var detector = DoubleTapDetector()
    _ = tap(&detector, shift, at: 0)
    #expect(tap(&detector, cmd, at: 0.3) == nil)
  }

  @Test func anUnchangedChangeIsIgnored() {
    var detector = DoubleTapDetector()
    _ = tap(&detector, shift, at: 0)
    // Caps Lock reports the same four modifiers.
    #expect(detector.modifiersChanged(to: 0, at: 0.15) == nil)
    #expect(tap(&detector, shift, at: 0.3) == shift)
  }
}

@Suite struct DoubleTapHotkeyTests {
  @Test func specsRoundTrip() throws {
    let shift = try #require(Hotkey("shift+shift"))
    #expect(shift.isDoubleTap)
    #expect(shift.spec == "shift+shift")
    #expect(shift.keycaps == ["⇧", "⇧"])
    #expect(Hotkey("command+cmd") == Hotkey(doubleTap: UInt32(cmdKey)))
    #expect(Hotkey("cmd+space")?.isDoubleTap == false)
  }

  @Test func repeatedModifiersWithAKeyAreNotAHotkey() {
    #expect(Hotkey("shift+shift+k") == nil)
    #expect(Hotkey("cmd+cmd+k") == nil)
    #expect(Hotkey("shift+cmd") == nil)
  }

  @Test func sidedSpecsRoundTrip() throws {
    let right = try #require(Hotkey("rshift+rshift"))
    #expect(right == Hotkey(doubleTap: UInt32(shiftKey), side: .right))
    #expect(right.spec == "rshift+rshift")
    #expect(right.keycaps == ["R⇧", "R⇧"])
    #expect(Hotkey("lcmd+lcmd")?.keycaps == ["L⌘", "L⌘"])
    #expect(Hotkey("roption+roption")?.spec == "roption+roption")
    #expect(Hotkey("rctrl+rctrl")?.side == .right)
    // The aliases plain specs take.
    #expect(Hotkey("rcommand+rcmd") == Hotkey("rcmd+rcmd"))
    #expect(Hotkey("lalt+lalt")?.spec == "loption+loption")
    // Both halves must agree, and a side names only a double tap.
    #expect(Hotkey("lshift+rshift") == nil)
    #expect(Hotkey("rshift+shift") == nil)
    #expect(Hotkey("rcmd+k") == nil)
  }

  @Test func aClickCyclesLeftRightThenEither() throws {
    let either = try #require(Hotkey("shift+shift"))
    #expect(either.nextSide?.spec == "lshift+lshift")
    #expect(either.nextSide?.nextSide?.spec == "rshift+rshift")
    #expect(either.nextSide?.nextSide?.nextSide == either)
    #expect(Hotkey("cmd+k")?.nextSide == nil)
  }

  @Test func eitherSideOverlapsOneSideButTheSidesDont() throws {
    let either = try #require(Hotkey("shift+shift"))
    let left = try #require(Hotkey("lshift+lshift"))
    let right = try #require(Hotkey("rshift+rshift"))
    #expect(either.overlaps(right))
    #expect(right.overlaps(either))
    #expect(!left.overlaps(right))
    #expect(!right.overlaps(try #require(Hotkey("rcmd+rcmd"))))
    #expect(try #require(Hotkey("cmd+k")).overlaps(try #require(Hotkey("command+k"))))
  }

  @Test func modifierKeysHaveSides() {
    #expect(Hotkey.side(ofModifierKey: UInt16(kVK_RightShift)) == .right)
    #expect(Hotkey.side(ofModifierKey: UInt16(kVK_Command)) == .left)
    #expect(Hotkey.side(ofModifierKey: UInt16(kVK_ANSI_K)) == nil)
  }
}
