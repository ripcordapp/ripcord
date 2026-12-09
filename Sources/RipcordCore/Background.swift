import Foundation

/// What a `background` command's process writes, a line each: its status as it is now, a line to
/// show over the screen, or both. Every key is read when it's there and reads, so no line costs
/// the run.
public struct BackgroundAnswer: Decodable, Equatable, Sendable {
  /// Left out, the status before stands.
  @LenientKey public var status: Status? = nil
  @LenientKey public var hud: String? = nil
  /// The line's color, `#RRGGBB`, as a `run` command's.
  @LenientKey public var color: String? = nil

  public struct Status: Decodable, Equatable, Sendable {
    public let title: String
    /// When it turns itself off, ISO 8601 (`2026-12-03T10:00:00Z`): Ripcord counts down to it,
    /// and the process is what ends.
    @LenientKey public var endsAt: String? = nil
    /// The row's second line, in the time left's place: "While Xcode is running".
    @LenientKey public var subtitle: String? = nil
    /// Its `name`, in Ripcord's icon table or Tabler's own, in the extension's icon's place.
    @LenientKey public var icon: ExtensionList.Icon? = nil

    /// `endsAt` as a moment; nil without one, or for one that doesn't read.
    public var ends: Date? {
      endsAt.flatMap {
        (try? Date($0, strategy: .iso8601))
          ?? (try? Date($0, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
      }
    }
  }
}

/// What a `background` command started again at launch goes on from: when its status last said
/// it ends, left out for one that said no end.
public struct ExtensionResume: Encodable, Equatable, Sendable {
  public var endsAt: String? = nil

  public init(endsAt: Date? = nil) {
    self.endsAt = endsAt.map { $0.formatted(.iso8601) }
  }
}

/// What a `run` command's answer, or a `run` action's, asks of a background command of the same
/// extension, by name: `{"stop": "caffeinate"}`, or `{"start": "caffeinate", "arguments": {…}}`.
/// With both, the stop is what's done.
public struct ExtensionBackgroundAsk: Decodable, Equatable, Sendable {
  @LenientKey public var start: String? = nil
  @LenientKey public var stop: String? = nil
  @LenientKey public var arguments: [String: String]? = nil
}

/// One of an extension's background commands that is on, as every request to that extension
/// says it under the command's name in `running`: when its status says it ends, and the
/// arguments it was started with.
public struct ExtensionRunning: Encodable, Equatable, Sendable {
  public var endsAt: String? = nil
  public var arguments: [String: String]

  public init(endsAt: Date? = nil, arguments: [String: String] = [:]) {
    self.endsAt = endsAt.map { $0.formatted(.iso8601) }
    self.arguments = arguments
  }
}

extension ExtensionCommand {
  /// The background commands of the extension with this name that are on now, by command name;
  /// the app sets it, as only it runs them. Asked from the thread a run is on.
  public nonisolated(unsafe) static var running: @Sendable (String) -> [String: ExtensionRunning] =
    { _ in [:] }

  /// Whether a `background` command starts as Ripcord does: it names a checkbox preference in
  /// `launch`, and that's on, as set (`set`) or by its default.
  public func startsAtLaunch(preferences set: [String: String]) -> Bool {
    guard command.mode == "background", let name = command.launch,
      let preference = manifest.preferences?.first(where: { $0.name == name }),
      preference.type == "checkbox"
    else { return false }
    return (set[name] ?? preference.default) == "true"
  }
}

/// A `background` command while its process runs, for the root search's pinned row and the menu
/// bar.
public struct BackgroundStatus: Equatable, Sendable {
  /// The command's settings key.
  public let key: String
  /// What its status says; the command's title until it says one.
  public let title: String
  public let endsAt: Date?
  public let subtitle: String?
  /// Its status's icon, by name, and the extension's own.
  public let symbol: String?
  public let icon: URL?
  /// The command's title, which Stop names, and its extension's.
  public let command: String
  public let group: String

  public init(_ command: ExtensionCommand, status: BackgroundAnswer.Status?) {
    key = command.settingsKey
    title = status?.title ?? command.command.title
    endsAt = status?.ends
    subtitle = status?.subtitle
    symbol = status?.icon?.name
    icon = command.icon
    self.command = command.command.title
    group = command.manifest.title
  }
}

extension BackgroundStatus {
  /// `1h 30m` or `30s`, as Raycast's Coffee shows the time left, of a week at most: no seconds
  /// from a minute up, for a countdown that needn't tick every second.
  public static func format(_ time: TimeInterval) -> String {
    let whole = Int(min(max(time, 0), 7 * 24 * 3600).rounded(.up))
    let (hours, minutes, rest) = (whole / 3600, whole % 3600 / 60, whole % 60)
    let parts = [
      hours > 0 ? "\(hours)h" : nil,
      minutes > 0 ? "\(minutes)m" : nil,
      rest > 0 && whole < 60 ? "\(rest)s" : nil,
    ].compactMap { $0 }
    return parts.isEmpty ? "0s" : parts.joined(separator: " ")
  }
}

extension Search {
  /// While a `background` command runs, a row in the root search's Active section saying what
  /// its status does and how long is left, whose Return stops it.
  public static func backgroundRows(_ statuses: [BackgroundStatus], now: Date = .now)
    -> [SearchResult]
  {
    statuses.map { status in
      let left = status.endsAt.map {
        "\(BackgroundStatus.format(max(0, $0.timeIntervalSince(now)))) left"
      }
      var row = SearchResult(
        id: "background:\(status.key)", title: status.title,
        subtitle: status.subtitle ?? left ?? status.group,
        keyword: nil, kind: .command, action: .stopBackground(status.key), thumbnail: status.icon)
      // The extension's own icon when it has one, as its commands' rows; the named one is the
      // menu bar's, and the row's for an extension without an icon.
      if status.icon == nil { row.symbol = status.symbol }
      row.menu = [
        MenuAction(
          title: "Stop \(status.command)", symbol: "xmark", shortcut: "↵",
          action: .stopBackground(status.key))
      ]
      return row
    }
  }
}

/// The `background` commands that run, kept in a file so the next launch starts them again,
/// unless the Mac restarted meanwhile, and puts right what a Ripcord that went without quitting
/// left.
public struct BackgroundState: Codable, Equatable, Sendable {
  public var running: [Entry] = []
  /// The Mac's boot session that what's in `running` was left in, set as a launch deals with it:
  /// a start or a quit before that keeps the one read, so a restart still tells.
  public var boot: String? = nil

  public struct Entry: Codable, Equatable, Sendable {
    /// The command's settings key.
    public let key: String
    public var arguments: [String: String]
    /// When its status last said it ends.
    public var endsAt: Date? = nil
    /// Its process and when that started, in microseconds, which tells it from another that got
    /// its number since. Kept while it runs, gone once Ripcord stopped it to quit: one still
    /// there at launch went on without Ripcord, and is stopped and cleaned up after.
    public var pid: Int32? = nil
    public var startedAt: Int64? = nil

    public init(key: String, arguments: [String: String], endsAt: Date? = nil) {
      self.key = key
      self.arguments = arguments
      self.endsAt = endsAt
    }

    /// Whether the next launch starts it again: not one whose time ran out meanwhile.
    public func resumes(at now: Date) -> Bool { endsAt.map { $0 > now } ?? true }
  }

  public init(running: [Entry] = [], boot: String? = nil) {
    self.running = running
    self.boot = boot
  }

  public static var url: URL {
    URL.applicationSupportDirectory.appending(path: "Ripcord/background.json")
  }

  /// Nothing running, for no file or one that doesn't read.
  public static func load(from url: URL) -> BackgroundState {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return (try? decoder.decode(BackgroundState.self, from: Data(contentsOf: url)))
      ?? BackgroundState()
  }

  public func save(to url: URL) {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
    guard let data = try? encoder.encode(self) else { return }
    try? FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? data.write(to: url, options: .atomic)
  }

  /// Whether the Mac restarted since what's in `running` was left (`session` is the boot session
  /// now): it isn't started again then, as Raycast's Coffee isn't. Not so when either is unknown,
  /// as in a file an older Ripcord wrote.
  public func precedesBoot(_ session: String? = BackgroundState.bootSession) -> Bool {
    guard let boot, let session else { return false }
    return boot != session
  }

  /// The kernel's name for this boot, new at every start of the Mac: unlike its boot time, it
  /// doesn't move when the clock is set.
  public static var bootSession: String? {
    var size = 0
    guard sysctlbyname("kern.bootsessionuuid", nil, &size, nil, 0) == 0 else { return nil }
    var buffer = [UInt8](repeating: 0, count: size)
    guard sysctlbyname("kern.bootsessionuuid", &buffer, &size, nil, 0) == 0 else { return nil }
    return String(decoding: buffer.prefix { $0 != 0 }, as: UTF8.self)
  }

  /// With `entry` in the place of the one for its command, or added.
  public func setting(_ entry: Entry) -> BackgroundState {
    BackgroundState(running: running.filter { $0.key != entry.key } + [entry], boot: boot)
  }

  public func removing(_ key: String) -> BackgroundState {
    BackgroundState(running: running.filter { $0.key != key }, boot: boot)
  }
}

/// The `privileged:<command line>` permission: a sudoers rule that lets Ripcord run exactly the
/// command lines an extension declares, as root and without a password. Lid Awake's rule, for any
/// first-party extension.
public enum Privileged {
  /// The command lines `manifest` may be allowed, in its order: none unless it's Ripcord's own
  /// and named as the Store names one, and only those written plainly, as they go into a sudoers
  /// line and a root shell as they are.
  public static func commands(of manifest: ExtensionManifest) -> [String] {
    guard manifest.author == "Ripcord", isName(manifest.name) else { return [] }
    return (manifest.permissions ?? []).compactMap { permission in
      guard permission.hasPrefix("privileged:") else { return nil }
      let line = String(permission.dropFirst("privileged:".count))
      return isPlain(line) ? line : nil
    }
  }

  /// Lowercase letters, digits and hyphens, as the Store installs: sudo skips a rule file with a
  /// dot in its name, and a linked folder's manifest could name anything.
  static func isName(_ name: String) -> Bool {
    !name.isEmpty && name.allSatisfy { $0.isASCII && ($0.isLowercase || $0.isNumber || $0 == "-") }
  }

  /// A tool of macOS and its arguments, a space between each, of letters, digits and `._-`
  /// only: nothing sudoers or a shell reads as more than itself, so no wildcard either, and no
  /// path, so nothing the user's account can write runs as root.
  static func isPlain(_ line: String) -> Bool {
    let parts = line.split(separator: " ", omittingEmptySubsequences: false)
    guard let tool = parts.first,
      let root = ["/usr/bin/", "/usr/sbin/", "/bin/", "/sbin/"].first(where: tool.hasPrefix)
    else { return false }
    return !line.contains("..")
      && ([tool.dropFirst(root.count)] + parts.dropFirst()).allSatisfy { part in
        !part.isEmpty
          && part.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "._-".contains($0)) }
      }
  }

  /// `/etc/sudoers.d/ripcord-<name>`: the built-in Lid Awake's for an extension named `lid-awake`,
  /// so a Mac that allowed that one needs no password again.
  public static func rulePath(for name: String) -> String { "/etc/sudoers.d/ripcord-\(name)" }

  /// The rule file's lines: a comment naming the extension, and `user` allowed its commands;
  /// nil with no command to allow, or for a user name that isn't a plain short one.
  public static func rule(user: String, manifest: ExtensionManifest) -> [String]? {
    let commands = commands(of: manifest)
    guard !commands.isEmpty, !user.isEmpty,
      user.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "._-".contains($0)) })
    else { return nil }
    return [
      "# Ripcord \(title(of: manifest))",
      "\(user) ALL=(root) NOPASSWD: \(commands.joined(separator: ", "))",
    ]
  }

  /// The extension's title as the rule's comment and the password prompts name it: its plain
  /// letters, digits and spaces.
  public static func title(of manifest: ExtensionManifest) -> String {
    manifest.title.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == " ") }
  }
}
