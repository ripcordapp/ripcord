import Foundation
import Testing
import os

@testable import RipcordCore

@Suite struct BackgroundTests {
  /// An extension in a folder of its own, as installed ones sit, with one `background` command
  /// that runs `script` with sh and cleans up with `cleanup`; and where its data goes.
  private func probe(_ script: String, cleanup: String? = nil) throws -> (
    command: ExtensionCommand, data: URL, remove: () -> Void
  ) {
    let home = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let folder = home.appending(path: "extensions/probe")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for (name, body) in [("run", script), ("cleanup", cleanup ?? "")] {
      let file = folder.appending(path: name)
      try Data(("#!/bin/sh\n" + body + "\n").utf8).write(to: file)
      try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
    }
    let manifest = """
      {"apiVersion": 1, "name": "probe", "title": "Probe", "commands": [
        {"name": "awake", "title": "Probe Awake", "mode": "background", "run": "run"\
      \(cleanup == nil ? "" : #", "cleanup": "cleanup now""#),
         "arguments": [{"name": "minutes", "type": "text", "placeholder": "Minutes", "optional": true}]},
        {"name": "pick", "title": "Pick", "mode": "list", "run": "run", "cleanup": "cleanup"}]}
      """
    try Data(manifest.utf8).write(to: folder.appending(path: "ripcord.json"))
    let data = home.appending(path: "data")
    let command = try #require(
      ExtensionCommand.scan(home.appending(path: "extensions"), data: data).first)
    return (command, data, { try? FileManager.default.removeItem(at: home) })
  }

  @Test func aBackgroundCommandIsScannedWithItsCleanupAndDataFolder() throws {
    let (command, data, remove) = try probe("true", cleanup: "true")
    defer { remove() }
    #expect(command.settingsKey == "extension:probe/awake")
    #expect(command.cleanup?.url.lastPathComponent == "cleanup")
    #expect(command.cleanup?.arguments == ["now"])
    #expect(command.data?.path == data.appending(path: "probe").path)
    // Only a background command has one to run.
    let list = try #require(
      ExtensionCommand.scan(command.folder.deletingLastPathComponent()).last)
    #expect(list.command.mode == "list" && list.cleanup == nil)
    // Scanned with no place for data, as the tests' others are, it gets none.
    #expect(list.data == nil)
  }

  @Test func aCleanupOutsideTheFolderIsNotRun() throws {
    let (command, _, remove) = try probe("true")
    defer { remove() }
    var manifest = command.command
    manifest.cleanup = "../../elsewhere"
    let outside = ExtensionCommand(
      folder: command.folder, manifest: command.manifest, command: manifest)
    #expect(outside.cleanup == nil)
  }

  @Test func aStatusLineReadsWithWhatItHas() throws {
    func read(_ line: String) throws -> BackgroundAnswer {
      try JSONDecoder().decode(BackgroundAnswer.self, from: Data(line.utf8))
    }
    let full = try read(
      #"{"status": {"title": "Caffeinated", "endsAt": "2026-12-03T10:00:00Z", "icon": {"name": "coffee"}}, "hud": "On"}"#
    )
    #expect(full.status?.title == "Caffeinated")
    #expect(full.status?.ends == Date(timeIntervalSince1970: 1_796_292_000))
    #expect(full.status?.icon?.name == "coffee")
    #expect(full.hud == "On")
    let zoned = try read(#"{"status": {"title": "On", "endsAt": "2026-12-03T19:00:00+09:00"}}"#)
    #expect(zoned.status?.ends == Date(timeIntervalSince1970: 1_796_292_000))
    // An end that doesn't read costs neither the title nor the line.
    let bad = try read(#"{"status": {"title": "On", "endsAt": 5, "icon": "cup"}}"#)
    #expect(bad.status?.title == "On" && bad.status?.ends == nil && bad.status?.icon == nil)
    // A line with no status leaves the one before; one that isn't a status is as none.
    #expect(try read(#"{"hud": "Low battery"}"#).status == nil)
    #expect(try read(#"{"status": "on"}"#).status == nil)
  }

  @Test func theRequestCarriesTheArgumentsAndWhatToResumeFrom() throws {
    let (command, _, remove) = try probe("true")
    defer { remove() }
    let plain = command.request(query: "", arguments: ["minutes": "5"])
    #expect(
      String(decoding: plain, as: UTF8.self)
        == #"{"apiVersion":1,"arguments":{"minutes":"5"},"command":"awake","preferences":{},"query":""}"#
    )
    let end = Date(timeIntervalSince1970: 1_796_292_000)
    let resumed = command.request(
      query: "", arguments: ["minutes": "5"], resume: ExtensionResume(endsAt: end))
    #expect(
      String(decoding: resumed, as: UTF8.self).contains(
        #""resume":{"endsAt":"2026-12-03T10:00:00Z"}"#))
    // One that said no end is told only that it's a resume.
    let endless = command.request(query: "", resume: ExtensionResume())
    #expect(String(decoding: endless, as: UTF8.self).contains(#""resume":{}"#))
  }

  @Test func everyRequestSaysWhatIsOn() throws {
    let (command, _, remove) = try probe("true")
    defer { remove() }
    let end = Date(timeIntervalSince1970: 1_796_292_000)
    let request = command.request(
      query: "",
      running: [
        "awake": ExtensionRunning(endsAt: end, arguments: ["minutes": "5"]),
        "other": ExtensionRunning(),
      ])
    #expect(
      String(decoding: request, as: UTF8.self).contains(
        #""running":{"awake":{"arguments":{"minutes":"5"},"endsAt":"2026-12-03T10:00:00Z"},"other":{"arguments":{}}}"#
      ))
    // Left out with none on, as the app says of an extension that runs nothing.
    #expect(!String(decoding: command.request(query: ""), as: UTF8.self).contains("running"))
  }

  @Test func anAnswerMayStartOrStopABackgroundCommand() throws {
    let stop = try JSONDecoder().decode(
      ExtensionRunner.RunAnswer.self,
      from: Data(#"{"background": {"stop": "awake"}, "hud": "Probe stopped"}"#.utf8))
    #expect(stop.background?.stop == "awake" && stop.hud == "Probe stopped")
    let start = try ExtensionRunner.actionAnswer(
      Data(#"{"background": {"start": "awake", "arguments": {"minutes": "5"}}}"#.utf8)
    ).get()
    #expect(start.background?.start == "awake")
    #expect(start.background?.arguments == ["minutes": "5"])
    // One that doesn't read costs the answer nothing.
    let bad = try JSONDecoder().decode(
      ExtensionRunner.RunAnswer.self, from: Data(#"{"background": "awake", "hud": "On"}"#.utf8))
    #expect(bad.background == nil && bad.hud == "On")
  }

  @Test func aCommandStartsAtLaunchWhileItsCheckboxIsOn() throws {
    let manifest = try manifest(
      #"""
      {"apiVersion": 1, "name": "p", "title": "P", "preferences": [
        {"name": "start", "type": "checkbox"}, {"name": "on", "type": "checkbox", "default": "true"},
        {"name": "text", "type": "text", "default": "true"}],
       "commands": [
        {"name": "a", "title": "A", "mode": "background", "run": "a", "launch": "start"},
        {"name": "b", "title": "B", "mode": "background", "run": "b", "launch": "on"},
        {"name": "c", "title": "C", "mode": "background", "run": "c", "launch": "text"},
        {"name": "d", "title": "D", "mode": "background", "run": "d"},
        {"name": "e", "title": "E", "mode": "run", "run": "e", "launch": "on"}]}
      """#)
    func starts(_ index: Int, _ set: [String: String] = [:]) -> Bool {
      ExtensionCommand(
        folder: URL(fileURLWithPath: "/tmp/p"), manifest: manifest,
        command: manifest.commands[index], icon: nil
      ).startsAtLaunch(preferences: set)
    }
    #expect(!starts(0) && starts(0, ["start": "true"]))
    #expect(starts(1) && !starts(1, ["on": "false"]))
    // Only a checkbox, only a background command, and only one that names it.
    #expect(!starts(2) && !starts(3) && !starts(4))
  }

  @Test func eachLineIsHandedOverAndTheDataFolderIsThere() throws {
    let (command, data, remove) = try probe(
      #"""
      cat > /dev/null
      [ -d "$RIPCORD_DATA" ] || exit 3
      printf '{"status": {"title": "%s"}}\n' "$RIPCORD_DATA"
      printf 'not a status\n{"hud":\n "Done"}\n'
      """#)
    defer { remove() }
    let answers = OSAllocatedUnfairLock(initialState: [BackgroundAnswer]())
    let result = ExtensionRunner.background(
      command, arguments: [:], path: "/usr/bin:/bin", cancel: ExtensionRunner.Cancel()
    ) { answer in answers.withLock { $0.append(answer) } }
    #expect((try? result.get()) != nil)
    let got = answers.withLock { $0 }
    #expect(got.map(\.status?.title) == [data.appending(path: "probe").path + "/", nil])
    #expect(got.last?.hud == "Done")
  }

  @Test func itRunsOnWithNothingWrittenUntilItIsStopped() throws {
    let (command, _, remove) = try probe("exec /bin/sleep 30")
    defer { remove() }
    let pid = OSAllocatedUnfairLock<Int32?>(initialState: nil)
    let cancel = ExtensionRunner.Cancel { id in pid.withLock { $0 = id } }
    let started = Date()
    // Past the 2 seconds another mode has to answer in.
    Thread.detachNewThread {
      Thread.sleep(forTimeInterval: 2.3)
      cancel.cancel()
    }
    let result = ExtensionRunner.background(
      command, arguments: [:], path: "/usr/bin:/bin", cancel: cancel
    ) { _ in }
    #expect(throws: ExtensionRunner.Failure.cancelled) { try result.get() }
    #expect(Date().timeIntervalSince(started) >= 2.2)
    #expect(pid.withLock { $0 } != nil)
  }

  @Test func oneThatFailsSaysItsLastWords() throws {
    let (command, _, remove) = try probe("echo 'No battery' >&2; exit 2")
    defer { remove() }
    let result = ExtensionRunner.background(
      command, arguments: [:], path: "/usr/bin:/bin", cancel: ExtensionRunner.Cancel()
    ) { _ in }
    #expect(throws: ExtensionRunner.Failure.failed(2, "No battery")) { try result.get() }
  }

  @Test func theCleanupRunsWithTheRequestAndTheDataFolder() throws {
    let (command, data, remove) = try probe(
      "true", cleanup: #"printf '%s %s\n' "$1" "$(cat)" >> "$RIPCORD_DATA/cleanup.log""#)
    defer { remove() }
    ExtensionRunner.cleanup(command, arguments: ["minutes": "5"], path: "/usr/bin:/bin")
    let log = try String(
      contentsOf: data.appending(path: "probe/cleanup.log"), encoding: .utf8)
    #expect(log.hasPrefix("now {") && log.contains(#""arguments":{"minutes":"5"}"#))
  }

  @Test func everyRunHasItsExtensionsNameAndDataFolder() throws {
    let (command, data, remove) = try probe("true")
    defer { remove() }
    let environment = ExtensionRunner.environment(
      for: command, path: "/bin", base: ["HOME": "/Users/you", "PATH": "/nowhere"])
    #expect(
      environment == [
        "HOME": "/Users/you", "PATH": "/bin", "RIPCORD_EXTENSION": "probe",
        "RIPCORD_DATA": data.appending(path: "probe").path + "/",
      ])
    #expect(FileManager.default.fileExists(atPath: data.appending(path: "probe").path))
    #expect(
      ExtensionCommand.dataRoot(home: "/Users/you").path == "/Users/you/.config/ripcord/data")
  }

  @Test func aRowsBackgroundActionStartsTheCommandOfItsExtension() throws {
    let (command, _, remove) = try probe("true")
    defer { remove() }
    let list = try JSONDecoder().decode(
      ExtensionList.self,
      from: Data(
        #"""
        {"sections": [{"items": [{"id": "5", "title": "5 Minutes", "actions": [
          {"type": "background", "title": "Start", "command": "awake", "arguments": {"minutes": "5"}},
          {"type": "background", "title": "No command"}]}]}]}
        """#.utf8))
    let row = try #require(
      Search.extensionSections(for: "", list: list, command: command).first?.results.first)
    #expect(row.action == .startBackground("extension:probe/awake", arguments: ["minutes": "5"]))
    // One that names no command is left out, Configure Command… ending the menu.
    #expect(row.actions.count == 2)
  }

  @Test func aRunningCommandIsPinnedInActiveWithStop() throws {
    let (command, _, remove) = try probe("true")
    defer { remove() }
    let now = Date(timeIntervalSince1970: 1_796_292_000)
    let status = try JSONDecoder().decode(
      BackgroundAnswer.self,
      from: Data(
        #"{"status": {"title": "Awake", "endsAt": "2026-12-03T10:05:00Z", "icon": {"name": "coffee"}}}"#
          .utf8)
    ).status
    let sections = Search.sections(
      for: "", apps: [], quicklinks: [],
      background: [
        BackgroundStatus(command, status: status), BackgroundStatus(command, status: nil),
      ], now: now)
    let active = try #require(sections.first { $0.title == "Active" }).results
    #expect(active.map(\.title) == ["Awake", "Probe Awake"])
    #expect(active.map(\.subtitle) == ["5m left", "Probe"])
    #expect(active[0].action == .stopBackground("extension:probe/awake"))
    #expect(active[0].symbol == "coffee")
    #expect(active[0].actions.map(\.title) == ["Stop Probe Awake"])
    // Not an item: Return on it isn't counted for Suggestions.
    #expect(active[0].itemKey == nil)
    // Its own second line, in the time left's place.
    var said = try #require(status)
    said.subtitle = "While Xcode is running"
    #expect(
      Search.backgroundRows([BackgroundStatus(command, status: said)], now: now).first?.subtitle
        == "While Xcode is running")
  }

  @Test func showsTheTimeLeftAsRaycastDoes() {
    #expect(BackgroundStatus.format(5400) == "1h 30m")
    #expect(BackgroundStatus.format(3600) == "1h")
    #expect(BackgroundStatus.format(5340.5) == "1h 29m")
    #expect(BackgroundStatus.format(42) == "42s")
    #expect(BackgroundStatus.format(0) == "0s")
    #expect(BackgroundStatus.format(.infinity) == "168h")
  }

  @Test func pinnedRowsGoAboveOrBelowFavoritesWithDraftsLeftAtTheTop() throws {
    let (command, _, remove) = try probe("true")
    defer { remove() }
    let favorite = BuiltinCommand.searchSnippets.settingsKey
    let root = { (pinnedRows: PinnedRows) in
      Search.sections(
        for: "", apps: [], quicklinks: [], favorites: [favorite],
        drafts: SavedDrafts(snippet: Snippet(name: "Hi", text: "Hello")),
        background: [BackgroundStatus(command, status: nil)], pinnedRows: pinnedRows
      ).map(\.title).prefix(3)
    }
    #expect(root(.aboveFavorites) == ["Active", "Drafts", "Favorites"])
    #expect(root(.belowFavorites) == ["Drafts", "Favorites", "Active"])
  }

  @Test func readsPinnedRowsAboveFavoritesUnlessSetBelow() throws {
    let read = { (json: String) in
      try JSONDecoder().decode(Config.self, from: Data(json.utf8)).pinnedRows
    }
    #expect(try read(#"{"hotkey": "ctrl+space", "quicklinks": []}"#) == .aboveFavorites)
    #expect(try read(#"{"pinnedRows": "sideways"}"#) == .aboveFavorites)
    #expect(try read(#"{"pinnedRows": "belowFavorites"}"#) == .belowFavorites)
  }

  @Test func whatRunsIsKeptForTheNextLaunch() throws {
    let url = FileManager.default.temporaryDirectory.appending(
      path: "\(UUID().uuidString)/Ripcord/background.json")
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    // No file yet: nothing ran.
    #expect(BackgroundState.load(from: url) == BackgroundState())
    let end = Date(timeIntervalSince1970: 1_796_292_000)
    var timed = BackgroundState.Entry(
      key: "extension:probe/awake", arguments: ["minutes": "5"], endsAt: end)
    timed.pid = 123
    timed.startedAt = 1_796_291_700_000_000
    let state = BackgroundState()
      .setting(.init(key: "extension:probe/awake", arguments: [:]))
      .setting(.init(key: "extension:lid/on", arguments: [:]))
      .setting(timed)
    // One a command: started again, it takes the place of the one before.
    #expect(state.running.map(\.key) == ["extension:lid/on", "extension:probe/awake"])
    state.save(to: url)
    #expect(BackgroundState.load(from: url) == state)
    #expect(
      try String(contentsOf: url, encoding: .utf8).contains(#""endsAt" : "2026-12-03T10:00:00Z""#))
    #expect(state.removing("extension:lid/on").running == [timed])
    // Started again unless its time ran out meanwhile; one with no end always is.
    #expect(timed.resumes(at: end.addingTimeInterval(-1)))
    #expect(!timed.resumes(at: end))
    #expect(state.running[0].resumes(at: .distantFuture))
  }

  @Test func whatRanBeforeTheMacRestartedIsToldByItsBootSession() throws {
    let url = FileManager.default.temporaryDirectory.appending(
      path: "\(UUID().uuidString)/Ripcord/background.json")
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    let coffee = BackgroundState.Entry(key: "extension:coffee/caffeinate", arguments: [:])
    // A file an older Ripcord wrote, or none: no session to tell by, so it's started again.
    #expect(!BackgroundState(running: [coffee]).precedesBoot("B"))
    #expect(!BackgroundState.load(from: url).precedesBoot("B"))
    let state = BackgroundState(running: [coffee], boot: "A")
    #expect(state.precedesBoot("B"))
    #expect(!state.precedesBoot("A"))
    #expect(!state.precedesBoot(nil))
    // A start, a stop and the file all keep the session, so a quit before the launch has dealt
    // with what was left doesn't hide the restart.
    state.setting(.init(key: "extension:lid/on", arguments: [:]))
      .removing("extension:coffee/caffeinate").save(to: url)
    #expect(BackgroundState.load(from: url).boot == "A")
    // The kernel's own reads, and is this boot's.
    let session = try #require(BackgroundState.bootSession)
    #expect(UUID(uuidString: session) != nil)
    #expect(!BackgroundState(running: [coffee], boot: session).precedesBoot())
  }

  private func manifest(_ json: String) throws -> ExtensionManifest {
    try JSONDecoder().decode(ExtensionManifest.self, from: Data(json.utf8))
  }

  @Test func theLidAwakeExtensionsRuleIsTheBuiltInsOwn() throws {
    let lidAwake = try manifest(
      #"""
      {"apiVersion": 1, "name": "lid-awake", "title": "Lid Awake", "author": "Ripcord",
       "permissions": ["exec", "privileged:/usr/bin/pmset -a disablesleep 0",
                       "privileged:/usr/bin/pmset -a disablesleep 1"], "commands": []}
      """#)
    // What the built-in Lid Awake wrote, at the path it wrote it to: allowed once, it stays so.
    #expect(
      Privileged.rule(user: "you", manifest: lidAwake) == [
        "# Ripcord Lid Awake",
        "you ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1",
      ])
    #expect(Privileged.rulePath(for: lidAwake.name) == "/etc/sudoers.d/ripcord-lid-awake")
    #expect(Privileged.rule(user: "you; rm", manifest: lidAwake) == nil)
  }

  @Test func onlyRipcordsOwnPlainCommandLinesAreAllowed() throws {
    func commands(
      author: String = "Ripcord", name: String = "probe", _ permissions: [String]
    ) throws -> [String] {
      let list = permissions.map { "\"\($0)\"" }.joined(separator: ", ")
      return Privileged.commands(
        of: try manifest(
          #"{"apiVersion": 1, "name": "\#(name)", "title": "P", "author": "\#(author)", "permissions": [\#(list)], "commands": []}"#
        ))
    }
    #expect(try commands(["network", "privileged:/bin/echo hi"]) == ["/bin/echo hi"])
    // Another's declares it to no effect.
    #expect(try commands(author: "meltin", ["privileged:/bin/echo hi"]).isEmpty)
    // A name sudo would skip, or that leaves /etc/sudoers.d.
    #expect(try commands(name: "pro.be", ["privileged:/bin/echo hi"]).isEmpty)
    #expect(try commands(name: "../x", ["privileged:/bin/echo hi"]).isEmpty)
    // Nothing a sudoers line or a shell reads as more than itself.
    let refused = [
      "echo hi", "/bin/echo *", "/bin/echo hi, ALL", "/bin/echo 'hi'", "/bin/echo  hi",
      "/bin/echo hi ", "/bin/../bin/echo", "/bin/echo $HOME", "/bin/echo a\\\\b", "",
      // Nor what the user's account could write: a tool of its own, or a script handed to one.
      "/Users/me/bin/tool", "/usr/local/bin/tool", "/bin/sh /tmp/x", "/usr/bin/sub/tool", "/bin/",
    ]
    for line in refused { #expect(try commands(["privileged:\(line)"]).isEmpty, "\(line)") }
    // A title's punctuation never reaches the rule's comment.
    let quoted = try manifest(
      #"{"apiVersion": 1, "name": "p", "title": "It's' # 1\nALL", "author": "Ripcord", "permissions": ["privileged:/bin/echo"], "commands": []}"#
    )
    #expect(Privileged.rule(user: "you", manifest: quoted)?.first == "# Ripcord Its  1ALL")
  }
}
