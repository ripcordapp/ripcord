import Carbon.HIToolbox

/// A global shortcut such as "option+space", in the form Carbon's RegisterEventHotKey takes, or
/// a modifier pressed twice on its own, such as ⇧⇧ ("shift+shift"), as Raycast allows; a double
/// tap can keep to one side, as right ⇧ ("rshift+rshift").
public struct Hotkey: Equatable, Sendable {
  /// The side of the keyboard a double-tapped modifier is on; nil takes either.
  public enum Side: Sendable { case left, right }

  public let keyCode: UInt32
  public let modifiers: UInt32
  public let side: Side?

  /// Nil unless `spec` is modifiers including ⌘, ⌥ or ⌃, then "space", "return", an arrow
  /// ("left", "right", "up", "down"), a letter, a digit or a symbol key such as "[" or "`"; or
  /// "shift+space"; or one modifier twice.
  public init?(_ spec: String) {
    let parts = spec.lowercased().split(separator: "+").map {
      $0.trimmingCharacters(in: .whitespaces)
    }
    if parts.count == 2, let (flag, side) = Self.tapped(parts[0]),
      let (other, otherSide) = Self.tapped(parts[1]), flag == other, side == otherSide
    {
      self.init(doubleTap: flag, side: side)
      return
    }
    guard let key = parts.last, let code = Self.keyCodes[key] else { return nil }
    let flags = parts.dropLast().map { Self.modifierFlags[$0] }
    // "shift+shift+k" names no hotkey.
    guard flags.allSatisfy({ $0 != nil }), Set(flags).count == flags.count else { return nil }
    self.init(keyCode: code, modifiers: flags.compactMap { $0 }.reduce(0, |))
  }

  /// ⌃⌃, ⌥⌥, ⇧⇧ or ⌘⌘: `modifier` pressed twice with nothing else. Carbon can't register it;
  /// `DoubleTapDetector` spots it.
  public init?(doubleTap modifier: UInt32, side: Side? = nil) {
    guard Self.ordered.contains(where: { $0.flag == modifier }) else { return nil }
    keyCode = Self.doubleTapKeyCode
    modifiers = modifier
    self.side = side
  }

  public var isDoubleTap: Bool { keyCode == Self.doubleTapKeyCode }

  /// The same double tap on the next side, as Raycast's recorder cycles a clicked key: left,
  /// right, then either.
  public var nextSide: Hotkey? {
    guard isDoubleTap else { return nil }
    let next: Side? =
      switch side {
      case .left: .right
      case .right: nil
      case nil: .left
      }
    return Hotkey(doubleTap: modifiers, side: next)
  }

  /// Whether both fire on the same keys: equal, or the same double tap where one takes either
  /// side.
  public func overlaps(_ other: Hotkey) -> Bool {
    self == other
      || (isDoubleTap && keyCode == other.keyCode && modifiers == other.modifiers
        && (side == nil || other.side == nil))
  }

  /// The side a modifier key is on, from a flags-changed event's key code; nil for other keys.
  public static func side(ofModifierKey keyCode: UInt16) -> Side? {
    switch Int(keyCode) {
    case kVK_Command, kVK_Option, kVK_Shift, kVK_Control: .left
    case kVK_RightCommand, kVK_RightOption, kVK_RightShift, kVK_RightControl: .right
    default: nil
    }
  }

  /// A double tap's half of a spec: "shift", or "rshift" for the right one alone.
  private static func tapped(_ part: String) -> (UInt32, Side?)? {
    if let flag = modifierFlags[part] { return (flag, nil) }
    let side: Side? =
      switch part.first {
      case "l": .left
      case "r": .right
      default: nil
      }
    guard let side, let flag = ordered.first(where: { $0.name == part.dropFirst() })?.flag
    else { return nil }
    return (flag, side)
  }

  /// "L" or "R" before a double tap's keycap.
  private var sidePrefix: String {
    switch side {
    case .left: "L"
    case .right: "R"
    case nil: ""
    }
  }

  /// No key on any keyboard has this code.
  private static let doubleTapKeyCode: UInt32 = 0xFFFF

  /// A recorded key press; nil for keys a spec can't name, or a press without ⌘, ⌥ or ⌃ but
  /// ⇧Space.
  public init?(keyCode: UInt32, modifiers: UInt32) {
    let known = Self.ordered.map(\.flag).reduce(0, |)
    // Shift alone would take a capital letter away from every app on the Mac; Space has none, and
    // Raycast takes ⇧Space too.
    let required = UInt32(cmdKey | optionKey | controlKey)
    let shiftSpace = keyCode == UInt32(kVK_Space) && modifiers & known == UInt32(shiftKey)
    guard Self.keyCodes.values.contains(keyCode), modifiers & required != 0 || shiftSpace,
      // ⌘↵ saves in the panel's forms; taken globally it would never reach them.
      !(keyCode == UInt32(kVK_Return) && modifiers & known == UInt32(cmdKey))
    else { return nil }
    self.keyCode = keyCode
    self.modifiers = modifiers & known
    side = nil
  }

  /// The form the config file stores, e.g. "cmd+shift+k".
  public var spec: String {
    if isDoubleTap, let name = Self.ordered.first(where: { $0.flag == modifiers })?.name {
      let sided = sidePrefix.lowercased() + name
      return sided + "+" + sided
    }
    let key = Self.keyCodes.first { $0.value == keyCode }?.key ?? ""
    return (Self.ordered.filter { modifiers & $0.flag != 0 }.map(\.name) + [key])
      .joined(separator: "+")
  }

  /// Keycaps as macOS menus show them, e.g. ["⇧", "⌘", "K"] or ["⌘", "Space"]; a sided double
  /// tap's as Raycast shows them, ["R⇧", "R⇧"].
  public var keycaps: [String] {
    if isDoubleTap, let symbol = Self.ordered.first(where: { $0.flag == modifiers })?.symbol {
      return [sidePrefix + symbol, sidePrefix + symbol]
    }
    let key = Self.keyCodes.first { $0.value == keyCode }?.key ?? ""
    return Self.ordered.filter { modifiers & $0.flag != 0 }.map(\.symbol)
      + [Self.keycapNames[key] ?? key.uppercased()]
  }

  // ⌃⌥⇧⌘ is the order macOS menus print modifiers in.
  private static let ordered: [(flag: UInt32, name: String, symbol: String)] = [
    (UInt32(controlKey), "ctrl", "⌃"), (UInt32(optionKey), "option", "⌥"),
    (UInt32(shiftKey), "shift", "⇧"), (UInt32(cmdKey), "cmd", "⌘"),
  ]

  private static let modifierFlags: [String: UInt32] = [
    "cmd": UInt32(cmdKey), "command": UInt32(cmdKey),
    "option": UInt32(optionKey), "opt": UInt32(optionKey), "alt": UInt32(optionKey),
    "ctrl": UInt32(controlKey), "control": UInt32(controlKey),
    "shift": UInt32(shiftKey),
  ]

  private static let keycapNames = [
    "space": "Space", "return": "↵", "left": "←", "right": "→", "up": "↑", "down": "↓",
  ]

  private static let keyCodes: [String: UInt32] = [
    "space": kVK_Space, "return": kVK_Return,
    // For window layouts, which Rectangle and Raycast put on ⌃⌥ and the arrows.
    "left": kVK_LeftArrow, "right": kVK_RightArrow, "up": kVK_UpArrow, "down": kVK_DownArrow,
    "a": kVK_ANSI_A, "b": kVK_ANSI_B, "c": kVK_ANSI_C, "d": kVK_ANSI_D, "e": kVK_ANSI_E,
    "f": kVK_ANSI_F, "g": kVK_ANSI_G, "h": kVK_ANSI_H, "i": kVK_ANSI_I, "j": kVK_ANSI_J,
    "k": kVK_ANSI_K, "l": kVK_ANSI_L, "m": kVK_ANSI_M, "n": kVK_ANSI_N, "o": kVK_ANSI_O,
    "p": kVK_ANSI_P, "q": kVK_ANSI_Q, "r": kVK_ANSI_R, "s": kVK_ANSI_S, "t": kVK_ANSI_T,
    "u": kVK_ANSI_U, "v": kVK_ANSI_V, "w": kVK_ANSI_W, "x": kVK_ANSI_X, "y": kVK_ANSI_Y,
    "z": kVK_ANSI_Z,
    "0": kVK_ANSI_0, "1": kVK_ANSI_1, "2": kVK_ANSI_2, "3": kVK_ANSI_3, "4": kVK_ANSI_4,
    "5": kVK_ANSI_5, "6": kVK_ANSI_6, "7": kVK_ANSI_7, "8": kVK_ANSI_8, "9": kVK_ANSI_9,
    // Named by what they type unshifted on a US layout, as Raycast shows ⇧⌘[.
    "`": kVK_ANSI_Grave, "-": kVK_ANSI_Minus, "=": kVK_ANSI_Equal, "[": kVK_ANSI_LeftBracket,
    "]": kVK_ANSI_RightBracket, "\\": kVK_ANSI_Backslash, ";": kVK_ANSI_Semicolon,
    "'": kVK_ANSI_Quote, ",": kVK_ANSI_Comma, ".": kVK_ANSI_Period, "/": kVK_ANSI_Slash,
  ].mapValues { UInt32($0) }
}
