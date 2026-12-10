# Contributing

Build and run Ripcord as in the README's [Build from source](README.md#build-from-source). Before a
pull request, `swift test` and `swift format lint -r Sources Tests` should both pass.

Run `scripts/create-signing-certificate.sh` once, so Accessibility stays granted across
rebuilds instead of being granted again after each one (see
[Permissions](docs/permissions.md)). Its private key stays in your keychain; never commit it.

A new feature gets one row in the README's table, in both `README.md` and `README.ja.md`: an icon,
its name and one line. Details go on its settings page or in `docs/`, not the README.

## Performance

Search answers each keystroke in under 1 ms (p95, release build); `SearchLatencyTests` holds it,
and CI holds it to 5 ms on its slower runner.

The panel opens in under 25 ms (p95, release build, from the root search): the work between the
hotkey's action and the panel being ordered in, which each open logs as "panel opened in …"
(`/usr/bin/log stream --level debug --predicate 'subsystem == "io.github.meltin.ripcord"'`; zsh's
own `log` is something else). No test holds it, as it needs the running app: a change to what runs
before the panel is ordered in is measured by hand before it's merged, over 30 opens after 5 to
warm up. Open it with the hotkey, not with `open Ripcord.app`: that leaves Ripcord the frontmost
app, and with `inputSource` set, each open from an input method then waits some 9 ms for the input
method to be deactivated, which a hotkey's open doesn't (#440). `swift -O
scripts/open-latency.swift` times hotkey → panel on screen as a person sees it, Raycast and other
launchers too; that figure has no limit, as it varies by about 10 ms a run. Start either from the
root search: a command left open comes back for 90 seconds, and its rows draw faster or slower than
the root's.

## UI conventions

These settled after side-by-side comparisons with Raycast; new UI should follow them.

- **Sizes**: take text sizes and control sizes from `Metrics` (`Sources/Ripcord/Metrics.swift`),
  and draw a search-bar control with `.barControl(isFocused:)`, rather than writing numbers of a
  view's own. Measure a new kind against Raycast first and add it there.
- **Text fields**: put `.textInput()` on every text field in the panel (`SearchField`,
  `TextField`, `SecureField`). On the glass, SwiftUI hands the AppKit field under it a vibrant
  appearance that nothing blends, so typed text turns gray and placeholders dark.
- **Popovers**, outside the panel: give them `.presentationBackground(.regularMaterial)`. macOS 26's
  default Liquid Glass lets what's behind wash out the text, and `.thickMaterial` reads as opaque.
- **Scroll bars**: put `.thinScroller()` on every `ScrollView` and `List`, and use
  `ThinScrollView` for an AppKit one, as the panel's result list is. It draws a thin thumb
  while scrolling. The system's own turns thick, in its own gutter, when scroll bars are set to
  always show.
- **Nested corners**: a rounded row inside a rounded container gets the container's radius minus
  the inset between them, so the two curves run parallel.
- **Dropdowns in the panel**: draw the open list with `DropdownCard`, as a form's dropdown, a
  Script Command's argument and a list's filter do. No `Menu`, `Picker` or `NSMenu` there: the
  system's menu has its own look and a blue highlight. A card that runs past the panel's edge
  goes in a `FloatingCard`.
- **The pointer**: whatever can be clicked answers it, with `.onPointer`. SwiftUI's `.onHover`
  says nothing in a window without the keys, as a `FloatingCard`'s never has.
- **Searchable lists in a popover**: rounded rows with a soft highlight that follows the pointer
  and ↑↓ (held keys repeat), Return to pick, and the search field at the bottom, focused as it
  opens.

## Releasing

Releases are made on the maintainer's Mac, which holds the two keys they're signed with: the
certificate from `scripts/create-signing-certificate.sh`, and Sparkle's EdDSA key, made once with
`.build/artifacts/sparkle/Sparkle/bin/generate_keys` (after any `swift build`). Neither goes in the
repository. Back the EdDSA key up (`generate_keys -x <file>`): without it, no update can be signed
that installed copies will accept.

1. In `Resources/Info.plist`, raise `CFBundleShortVersionString`, and `CFBundleVersion` by one.
   Sparkle offers a release only when its `CFBundleVersion` is higher than the installed one.
2. Run `scripts/make-release.sh`. It builds the app, stops if it isn't signed with the
   certificate (an ad hoc build would make every update drop Accessibility), zips it with `ditto`,
   checks the zip's copy still verifies, writes `build/release/appcast.xml` with the zip's
   EdDSA signature, and makes `build/release/Ripcord.dmg` for downloading by hand (with dmgbuild
   through Nix). The zip stays what Sparkle and `install.sh` download.
3. Publish the three files: `gh release create v<version> --title "Ripcord <version>" --notes "…"
   build/release/Ripcord.zip build/release/appcast.xml build/release/Ripcord.dmg`. Every release
   needs its `appcast.xml`: Ripcord reads the feed from the latest release, and without it the
   check fails.
