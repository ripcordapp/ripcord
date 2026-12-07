import Foundation

/// Spots a modifier pressed twice on its own, as Raycast's ⇧⇧ hotkeys: each press goes down and
/// comes up with no other modifier or key, and the second starts soon after the first ends.
/// Fed the modifiers held after every change, as Carbon flags of ⌃⌥⇧⌘ only, and the side of the
/// key that changed.
public struct DoubleTapDetector: Sendable {
  /// The longest a tap may be held, and the longest gap between the two.
  public static let interval: TimeInterval = 0.35

  private var held: UInt32 = 0
  /// The sides of the press's modifier that are down: both for a moment when typed fast.
  private var sidesDown: Set<Hotkey.Side> = []
  /// The press in progress, if it's one modifier alone.
  private var press: (modifier: UInt32, side: Hotkey.Side?, at: TimeInterval)?
  /// The tap just finished, waiting for its second.
  private var tap: (modifier: UInt32, side: Hotkey.Side?, at: TimeInterval)?

  public init() {}

  /// The double tap this change completes, if any: on the side both taps were, or either side
  /// when they were on different ones.
  public mutating func modifiersChanged(
    to modifiers: UInt32, side: Hotkey.Side? = nil, at time: TimeInterval
  ) -> Hotkey? {
    guard modifiers != held else {
      // Caps Lock and fn change the flags without changing these four; the other side of the
      // modifier pressed does too, which comes down before the first is up when typed fast.
      guard let side, let press else { return nil }
      if sidesDown.remove(side) != nil { return nil }
      sidesDown.insert(side)
      // Left then right rolled together: the left tap ends as the right one starts.
      let completed = release(press, at: time)
      self.press = (press.modifier, side, time)
      return completed
    }
    defer { held = modifiers }
    if modifiers == 0 {
      sidesDown = []
      guard let press else { return nil }
      self.press = nil
      return release(press, at: time)
    }
    // One modifier coming down from none starts a press; anything else is a chord.
    if held == 0, modifiers.nonzeroBitCount == 1 {
      press = (modifiers, side, time)
      sidesDown = side.map { [$0] } ?? []
    } else {
      press = nil
      tap = nil
    }
    return nil
  }

  /// `press` let go of at `time`: the second tap of a pair, or the first.
  private mutating func release(
    _ press: (modifier: UInt32, side: Hotkey.Side?, at: TimeInterval), at time: TimeInterval
  ) -> Hotkey? {
    guard time - press.at <= Self.interval else {
      tap = nil
      return nil
    }
    if let tap, tap.modifier == press.modifier, press.at - tap.at <= Self.interval {
      guard tap.side == press.side else {
        // Left then right: either side's double tap, and the right one may yet be the first
        // of a one-sided pair.
        self.tap = (press.modifier, press.side, time)
        return Hotkey(doubleTap: press.modifier)
      }
      self.tap = nil
      return Hotkey(doubleTap: press.modifier, side: press.side)
    }
    tap = (press.modifier, press.side, time)
    return nil
  }

  /// A key or a mouse button went down: whatever was pressed is part of a shortcut, a ⌘-click
  /// or typing, not a tap.
  public mutating func keyPressed() {
    press = nil
    tap = nil
  }
}
