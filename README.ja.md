<div align="center">
    <img src="./Resources/AppIcon.svg" alt="Ripcord logo" width="128" height="128">
    <h1>Ripcord</h1>
    <p><a href="./README.md">English</a> / 日本語</p>
</div>

> Apple silicon の Mac で常駐する小さなランチャー。Swift と AppKit で書いています。

<p align="center"><img src="./docs/screenshot.png" alt="1200*1.08 を計算した Ripcord のパネル" width="600"></p>

⌘Space でパネルが開きます。入力してアプリを開いたり、計算（`1+2*3`）したり、ドルを地域の通貨に換算（`$17`、[Coinbase](https://docs.cdp.coinbase.com/coinbase-app/track-apis/exchange-rates) の最新レート）したり、次の機能を使ったりできます。多くは Raycast と同じ操作で動きます。

<table>
  <tr>
    <td><img src="./docs/icons/applications.svg" width="24" height="24" alt=""></td>
    <td><b>Applications</b></td>
    <td>アプリを日本語名でも英語名でも開く。エイリアスとホットキーも付けられ、よく開くものほど上に出る。</td>
  </tr>
  <tr>
    <td><img src="./docs/icons/search-files.svg" width="24" height="24" alt=""></td>
    <td><b>Search Files</b></td>
    <td>空の検索欄で Space を押すとファイルを名前で、<code>in</code> と Space で中の文字で探せる。</td>
  </tr>
  <tr>
    <td><img src="./docs/icons/quicklinks.svg" width="24" height="24" alt=""></td>
    <td><b>Quicklinks</b></td>
    <td><code>g swift</code> のようにキーワードで検索やリンクを開く。</td>
  </tr>
  <tr>
    <td><img src="./docs/icons/clipboard-history.svg" width="24" height="24" alt=""></td>
    <td><b>Clipboard History</b></td>
    <td>コピーしたテキスト・画像・ファイルを検索して貼り付ける。</td>
  </tr>
  <tr>
    <td><img src="./docs/icons/snippets.svg" width="24" height="24" alt=""></td>
    <td><b>Snippets</b></td>
    <td>保存したテキストを貼り付ける。キーワードの入力でも展開する。</td>
  </tr>
  <tr>
    <td><img src="./docs/icons/system-actions.svg" width="24" height="24" alt=""></td>
    <td><b>System Actions</b></td>
    <td>ロック、スリープ、音楽と音量の操作、アプリの終了。</td>
  </tr>
  <tr>
    <td><img src="./docs/icons/window-management.svg" width="24" height="24" alt=""></td>
    <td><b>Window Management</b></td>
    <td>最前面のウインドウを半分・4分の1・3分の1に配置する。</td>
  </tr>
  <tr>
    <td><img src="./docs/icons/notes.svg" width="24" height="24" alt=""></td>
    <td><b>Notes</b></td>
    <td>小さなフローティングウインドウで書く Markdown のノート。</td>
  </tr>
  <tr>
    <td><img src="./docs/icons/script-commands.svg" width="24" height="24" alt=""></td>
    <td><b>Script Commands</b></td>
    <td>Raycast の Script Commands を引数付きで実行する。</td>
  </tr>
  <tr>
    <td><img src="./docs/icons/emoji.svg" width="24" height="24" alt=""></td>
    <td><b>Emoji &amp; Symbols</b></td>
    <td>絵文字と記号を英語でも日本語でも検索する。</td>
  </tr>
</table>

これらは本体に組み込まれています。そのほかの機能は [ripcordapp/extensions](https://github.com/ripcordapp/extensions) の拡張機能で、パネルの **Store** コマンドで一覧を見てインストールできます（Bookmarks、Git Repos、Color Picker、Clean Keyboard、Date Picker、Coffee、Sleep Timer、Lid Awake、CleanShot X、Cra、Google Chrome、HTTP Status Codes、Dummy Text など）。インストールした拡張機能は、Settings › Extensions にそれぞれのページができます。仕組みは [Extensions](./docs/design/extensions.md) にあります。

## はじめかた

まず ⌘Space を空けてください。Spotlight のショートカットを切り、ほかのランチャーの割り当ても外します。あとから Settings で別のホットキーにもできます。

1. 次のどれかで入れます。
   - ターミナルで次のコマンドを実行します。`/Applications` に入れて起動します。

     ```sh
     curl -fsSL https://raw.githubusercontent.com/ripcordapp/ripcord/main/install.sh | sh
     ```

   - Homebrew なら `brew install --cask meltin/tap/ripcord` です。
   - 手で入れるなら、[Releases](https://github.com/ripcordapp/ripcord/releases) から `Ripcord.dmg` をダウンロードして開き、Ripcord を Applications にドラッグします。
2. Ripcord は自己署名の証明書で署名していて公証を受けていないため、ブラウザや Homebrew で入れたものは、初回の起動を macOS に止められます。`xattr -dr com.apple.quarantine /Applications/Ripcord.app` を実行するか、Control キーを押しながらアプリをクリックして「開く」を選んでください。curl のコマンドで入れたものは、そのまま起動できます。

macOS 26 以降の Apple silicon の Mac で動きます。貼り付けとスニペットのキーワード展開にはアクセシビリティの許可が要り、最初の貼り付けで確認されます（[Permissions](./docs/permissions.md)）。

### アップデート

1 日に 1 回新しいリリースを確かめ、あればインストールを勧めます（[Sparkle](https://sparkle-project.org) を使います）。Check for Updates はメニューバーのメニュー、パネルの ⌘K、検索、Settings › About から使えます。毎日の確認も Settings › About で止められます。0.1.0 にはアップデーターがないため、その次のリリースは一度だけ手で入れてください。Nix で入れたものは Nix で更新します。

### Nix で入れる

```sh
nix profile add github:ripcordapp/ripcord
# インストールせずに試す
nix build github:ripcordapp/ripcord && open result/Applications/Ripcord.app
```

flake はホストの Xcode 26 以降でビルドします。SwiftUI の `@State` はマクロで、そのプラグインは Xcode にしか入っておらず、nixpkgs の Swift では展開できないためです。そのためビルドは Nix のサンドボックスの外で動きます。macOS の既定の `sandbox = false` か `relaxed` なら動きます。

## ソースからビルド

Xcode 26 以降が要ります。

```sh
scripts/build-app.sh
open build/Ripcord.app
swift test
```

## ドキュメント（英語）

- [Permissions](./docs/permissions.md): 貼り付けとキーワード展開に要るアクセシビリティの許可
- [Configuration](./docs/configuration.md): `~/.config/ripcord/config.json` の全項目
- [Command line](./docs/command-line.md): `ripcord` コマンドと MCP サーバー

## 既知の制限

macOS が用意していない手段で回避するより、そのままにしているものです。

- Notes: Ripcord Notes と、Raycast Notes のようにアプリを前に出さないほかのフローティングウインドウを両方開いていると、もう一方をクリックしてもキー入力が Ripcord Notes に残ることがあります（[#73](https://github.com/ripcordapp/ripcord/issues/73)）。普通のアプリをクリックすれば移ります。
- 拡張機能: アプリ向けの拡張機能は、マニフェストにあるバンドル ID と完全に一致するアプリだけを見つけます。ストア版の CleanShot X のように ID が違うビルドは見つからず、オンボーディングでその拡張機能を勧めず、拡張機能のアイコンもアプリのものになりません。
- Lid Awake（Store の拡張機能）: 蓋を閉じた Mac を起こしておくほかのアプリなど、同じ `pmset disablesleep` を設定するアプリと一緒に使うと、互いの設定を打ち消します。どちらかをオフにすると、もう一方がオンのままでも Mac はスリープできるようになります。Lid Awake がオンのあいだは、Ripcord の Sleep でも同じです。
- Quicklinks: ホットキーで `{query}` に入る選択テキストは、アクセシビリティで選択範囲を伝えるアプリからだけ取れます。ほかのアプリでは空のままにします。⌘C でコピーするとクリップボードの中身を置き換えてしまうためです。
- Snippets: 日本語入力のかなモードでは、打ったキーが1文字ずつ残るキーワード（母音や `nn` などを含まないもの）だけを、Expansion Mode が Immediately のときに展開します。Ripcord はキーの数だけ Backspace を送ってキーワードを消します。Raycast はどのキーワードでもそうするので、`;ka` が「；か」になっていると手前の1文字まで消えます。ローマ字入力を前提にしていて、JIS かな入力では濁点が前のかなにまとまります（[#79](https://github.com/ripcordapp/ripcord/issues/79)）。
- Snippets: Override System Snippets は macOS 自身のテキスト置換を止められず、ぶつかるキーワードを飛ばさなくなるだけです。After Delimiter のモードでは両方が入ることがあります。
- System Actions: Raycast にある Dismiss Notifications はありません。macOS には通知センターをアプリから消す方法がなく、アクセシビリティでボタンを押すしかありませんが、macOS が変わると壊れるためです（[#30](https://github.com/ripcordapp/ripcord/issues/30)）。

## ライセンス

Ripcord は [MIT](./LICENSE) ライセンスです。

パネルの操作に出る GitHub のアイコンは [it-icons](https://github.com/ouka-lab/it-icons) のもので、[MIT](./Resources/ThirdParty/GitHub-LICENSE.txt) です。絵文字の名前は Unicode の [CLDR](https://github.com/unicode-org/cldr-json) と [emoji-test.txt](https://unicode.org/Public/emoji/latest/emoji-test.txt) によるもので、[Unicode License](./Resources/ThirdParty/Unicode-LICENSE.txt) です。そのほかのアイコンは [Tabler Icons](https://github.com/tabler/tabler-icons) で、[MIT](./Resources/ThirdParty/Tabler-LICENSE.txt) です。アップデートは [Sparkle](https://github.com/sparkle-project/Sparkle) を使っていて、[そのライセンス](./Resources/ThirdParty/Sparkle-LICENSE.txt) に従います。
