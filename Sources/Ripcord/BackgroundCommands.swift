import AppKit
import RipcordCore
import os

/// Extensions' `background` commands while they run: a process each, started and stopped here
/// and never tied to a screen, its status for the root search and the menu bar, its `cleanup`
/// once it has ended, and what runs kept in a file for the next launch to start again.
@MainActor
final class BackgroundCommands {
  /// After every change, and each second while one counts down, for the menu bar and the panel.
  var onChange: () -> Void = {}

  private struct Run {
    let id = UUID()
    let command: ExtensionCommand
    let cancel: ExtensionRunner.Cancel
    /// Signalled off the main thread once the process has ended and its cleanup has run.
    let done = DispatchSemaphore(value: 0)
    var status: BackgroundAnswer.Status?
    /// Started by an answer that has its own line to show: the process's first isn't shown.
    var isQuiet = false
  }

  /// In the order started.
  private var runs: [Run] = []
  /// A command started again while it runs: what starts it once the one before has ended and
  /// cleaned up, as a cleanup after the new start would undo it.
  private var next: [String: () -> Void] = [:]
  private var state = BackgroundState.load(from: BackgroundState.url)
  private var timer: Timer?
  private var isQuitting = false
  /// What's on, by extension and command name, for every request to say: read from the threads
  /// the runs are on.
  private let on = OSAllocatedUnfairLock(initialState: [String: [String: ExtensionRunning]]())

  init() {
    ExtensionCommand.running = { [on] name in on.withLock { $0[name] ?? [:] } }
  }

  var statuses: [BackgroundStatus] { runs.map { BackgroundStatus($0.command, status: $0.status) } }
  var keys: [String] { runs.map(\.command.settingsKey) }

  /// Starts `command`'s process, in the place of the one it has running. `resumed` is what the
  /// last Ripcord left of it, for a start at launch. `quiet` leaves the line its first answer
  /// has to show unshown, for the caller that shows its own.
  func start(
    _ command: ExtensionCommand, arguments: [String: String], preferences: [String: String],
    resumed: BackgroundState.Entry? = nil, quiet: Bool = false
  ) {
    let key = command.settingsKey
    if let old = runs.first(where: { $0.command.settingsKey == key }) {
      next[key] = { [weak self] in
        self?.start(command, arguments: arguments, preferences: preferences, quiet: quiet)
      }
      return old.cancel.cancel()
    }
    let cancel = ExtensionRunner.Cancel { [weak self] pid in
      let startedAt = Self.startTime(of: pid)
      DispatchQueue.main.async { self?.started(key, pid: pid, at: startedAt) }
    }
    let run = Run(command: command, cancel: cancel, isQuiet: quiet)
    let (runID, done) = (run.id, run.done)
    runs.append(run)
    state = state.setting(.init(key: key, arguments: arguments, endsAt: resumed?.endsAt))
    state.save(to: BackgroundState.url)
    changed()
    let resume = resumed.map { ExtensionResume(endsAt: $0.endsAt) }
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let path = ScriptRunner.loginPath
      let result = ExtensionRunner.background(
        command, arguments: arguments, preferences: preferences, resume: resume, path: path,
        cancel: cancel
      ) { answer in
        DispatchQueue.main.async { self?.took(answer, from: runID) }
      }
      // Here, not on the main thread: quitting, and an update or uninstall, wait there for it.
      ExtensionRunner.cleanup(command, arguments: arguments, preferences: preferences, path: path)
      done.signal()
      DispatchQueue.main.async {
        guard let self, self.runs.contains(where: { $0.id == runID }) else { return }
        self.ended(runID)
        // Stopped says nothing; one that failed says why, as any command does.
        if case .failure(let failure) = result, failure != .cancelled {
          HUD.show("\(command.manifest.title): \(failure.message)", .failed)
        }
      }
    }
  }

  /// Stops `key`'s process; its row goes once it has ended.
  func stop(_ key: String) {
    next[key] = nil
    runs.first { $0.command.settingsKey == key }?.cancel.cancel()
    // Off for the next request at once, as a list asked again after its row stopped it.
    sayWhatIsOn()
  }

  /// Stops what `name`'s extension runs and waits until each has ended and cleaned up: before
  /// its folder, which holds the cleanup, is replaced or trashed, or its rule removed.
  /// shortcut: a process that ignores SIGTERM is given up on after the wait and left running;
  /// send SIGKILL then if an extension ever does.
  func stop(extension name: String) {
    let own = runs.filter { $0.command.manifest.name == name }
    for run in own {
      next[run.command.settingsKey] = nil
      run.cancel.cancel()
    }
    let deadline = DispatchTime.now() + ExtensionRunner.cleanupTimeout + 1
    for run in own {
      _ = run.done.wait(timeout: deadline)
      ended(run.id)
    }
  }

  /// As Ripcord quits: every process is stopped and cleaned up after, so nothing it set outlives
  /// Ripcord, and what ran stays in the file for the next launch to start again, if the Mac
  /// hasn't restarted by then.
  func quit() {
    isQuitting = true
    next = [:]
    for run in runs { run.cancel.cancel() }
    let deadline = DispatchTime.now() + ExtensionRunner.cleanupTimeout + 1
    for run in runs where run.done.wait(timeout: deadline) == .success {
      // Ended and cleaned up: the next launch has only to start it.
      guard let entry = state.running.first(where: { $0.key == run.command.settingsKey }) else {
        continue
      }
      var stopped = entry
      stopped.pid = nil
      stopped.startedAt = nil
      state = state.setting(stopped)
    }
    state.save(to: BackgroundState.url)
  }

  /// At launch: what the last Ripcord left running. One whose process it didn't stop, as after
  /// a crash, is stopped now and cleaned up after; then each starts again with the arguments it
  /// had, but one whose time ran out meanwhile, or that's turned off, which is cleaned up after
  /// instead, or gone. None starts again once the Mac has restarted since: one whose process
  /// wasn't stopped is cleaned up after. Then a command that starts at launch (`launches`) does,
  /// unless it was started again already, after any cleanup of its own. One started by hand
  /// before this ran, as when the settings didn't read at launch, is left as it is.
  func resume(
    _ commands: [ExtensionCommand], isOn: (ExtensionCommand) -> Bool,
    launches: (ExtensionCommand) -> Bool, preferences: [String: [String: String]]
  ) {
    let restarted = state.precedesBoot()
    let live = Set(keys)
    let left = state.running.filter { !live.contains($0.key) }
    // One whose process may still run stays in the file until it's stopped and cleaned up
    // after: a Ripcord that dies meanwhile leaves it for the launch after.
    // shortcut: that launch takes it for this boot's and starts it again after a restart, keep
    // the session it was left in with each entry if that's ever seen.
    state = BackgroundState(
      running: state.running.filter { $0.pid != nil || live.contains($0.key) },
      boot: BackgroundState.bootSession)
    state.save(to: BackgroundState.url)
    for command in commands
    where command.command.mode == "background" && isOn(command) && launches(command)
      && !live.contains(command.settingsKey)
      && !left.contains(where: { $0.key == command.settingsKey })
    {
      // Without the line it shows when started by hand, as Coffee's start on launch has none.
      start(
        command, arguments: [:], preferences: preferences[command.manifest.name] ?? [:],
        quiet: true)
    }
    for entry in left {
      let command = commands.first {
        $0.settingsKey == entry.key && $0.command.mode == "background"
      }
      let own = command.flatMap { preferences[$0.manifest.name] } ?? [:]
      let starts = !restarted && command.map(isOn) == true && entry.resumes(at: .now)
      // Stopped and cleaned up as Ripcord quit: only one whose time ran out is cleaned up after
      // once more, with nothing there to end it. Not after a restart, where a second cleanup
      // would take another app's hold on what it sets, as on the Mac's sleep.
      if entry.pid == nil, let command, starts {
        start(command, arguments: entry.arguments, preferences: own, resumed: entry)
        continue
      }
      let afresh = !starts && command.map { isOn($0) && launches($0) } == true
      DispatchQueue.global(qos: .userInitiated).async { [weak self] in
        if let pid = entry.pid, let startedAt = entry.startedAt {
          Self.end(pid, startedAt: startedAt)
        }
        if let command, !(restarted && entry.pid == nil) {
          ExtensionRunner.cleanup(
            command, arguments: entry.arguments, preferences: own, path: ScriptRunner.loginPath)
        }
        DispatchQueue.main.async {
          self?.forget(entry)
          guard let command, starts || afresh else { return }
          self?.start(
            command, arguments: starts ? entry.arguments : [:], preferences: own,
            resumed: starts ? entry : nil, quiet: !starts)
        }
      }
    }
  }

  /// A process the last Ripcord left is dealt with: out of the file, unless started since.
  private func forget(_ entry: BackgroundState.Entry) {
    guard state.running.contains(entry) else { return }
    state = state.removing(entry.key)
    state.save(to: BackgroundState.url)
  }

  private func started(_ key: String, pid: Int32, at startedAt: Int64?) {
    guard var entry = state.running.first(where: { $0.key == key }), !isQuitting else { return }
    entry.pid = pid
    entry.startedAt = startedAt
    state = state.setting(entry)
    state.save(to: BackgroundState.url)
  }

  private func took(_ answer: BackgroundAnswer, from id: UUID) {
    guard let index = runs.firstIndex(where: { $0.id == id }) else { return }
    if let line = answer.hud, !runs[index].isQuiet {
      HUD.show(line, ExtensionList.Icon.hex(answer.color).map(HUD.Mark.swatch) ?? .on)
    }
    runs[index].isQuiet = false
    guard let status = answer.status else { return }
    runs[index].status = status
    if var entry = state.running.first(where: { $0.key == runs[index].command.settingsKey }) {
      entry.endsAt = status.ends
      state = state.setting(entry)
      state.save(to: BackgroundState.url)
    }
    changed()
  }

  /// The run is over: its row goes, and it isn't started again at launch, unless Ripcord is
  /// what ended it, quitting. A start that waited for it goes ahead.
  private func ended(_ id: UUID) {
    guard let index = runs.firstIndex(where: { $0.id == id }) else { return }
    let key = runs[index].command.settingsKey
    runs.remove(at: index)
    if !isQuitting {
      state = state.removing(key)
      state.save(to: BackgroundState.url)
    }
    changed()
    next.removeValue(forKey: key)?()
  }

  private func changed() {
    let counts = runs.contains { $0.status?.ends != nil }
    if counts, timer == nil {
      let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
        MainActor.assumeIsolated { self?.onChange() }
      }
      // .common, so it keeps counting while a menu is open.
      RunLoop.main.add(timer, forMode: .common)
      self.timer = timer
    } else if !counts {
      timer?.invalidate()
      timer = nil
    }
    sayWhatIsOn()
    onChange()
  }

  /// What every request says is on: not a run being stopped, unless to start again.
  private func sayWhatIsOn() {
    let live = runs.filter { !$0.cancel.isCancelled || next[$0.command.settingsKey] != nil }
    let running = Dictionary(grouping: live, by: \.command.manifest.name).mapValues { own in
      Dictionary(
        own.map { run in
          let entry = state.running.first { $0.key == run.command.settingsKey }
          return (
            run.command.command.name,
            ExtensionRunning(endsAt: entry?.endsAt, arguments: entry?.arguments ?? [:])
          )
        }, uniquingKeysWith: { first, _ in first })
    }
    on.withLock { $0 = running }
  }

  /// When the process `pid` started, in microseconds; nil when there's none.
  nonisolated private static func startTime(of pid: Int32) -> Int64? {
    var info = kinfo_proc()
    var size = MemoryLayout<kinfo_proc>.stride
    var name = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
    guard sysctl(&name, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
    let time = info.kp_proc.p_starttime
    return Int64(time.tv_sec) * 1_000_000 + Int64(time.tv_usec)
  }

  /// Stops a process the last Ripcord left running, only while it's still that one, and waits
  /// for it to go: its cleanup and the next start come after.
  nonisolated private static func end(_ pid: Int32, startedAt: Int64) {
    guard startTime(of: pid) == startedAt else { return }
    kill(pid, SIGTERM)
    for _ in 0..<40 where startTime(of: pid) == startedAt { usleep(50_000) }
  }
}
