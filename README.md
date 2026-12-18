# AI CLI Launcher for macOS

Launch **Claude Code**, **OpenAI Codex CLI**, or **OpenCode** in a project folder from the Mac menu bar. Jump back to an open Terminal tab, resume a conversation, and check account usage without switching between CLI dashboards.

![AI CLI Launcher showing starred and color-coded projects with Claude, Codex, OpenCode and Resume buttons](screenshots/launcher.png)

*Both screenshots use sample projects, accounts and usage data.*

| What you want to do | How |
| --- | --- |
| Start coding in a project | Press **⌃⌥⌘M**, type a folder name, then press **⌘1** for Claude, **⌘2** for Codex, or **⌘3** for OpenCode. |
| Pick up where you left off | **⌘J** returns to an open tab. **⇧⌘R** resumes the last CLI for the selected project. |
| Check weekly limits and reset times | **⌘U** opens [AI Usage](#ai-usage), including Grok Build and Antigravity CLI where available. |
| Use only the terminal dashboard | Run `./aiuse/ai-usage-dashboard --once` from the source folder. No Swift build required. |

## Quick start

You need macOS 14 or later, Terminal.app, Swift 6 (Xcode or Command Line Tools), and at least one supported CLI installed and signed in. AI Usage needs `python3` on your login shell’s PATH. Check with `swift --version` and `python3 --version`.

This is a source distribution. [Download the ZIP](https://github.com/r14084/ai-cli-launcher-macos/archive/refs/heads/main.zip) and open the extracted folder in Terminal, or clone it with Git.

```sh
git clone https://github.com/r14084/ai-cli-launcher-macos.git
cd ai-cli-launcher-macos
```

**Before opening the app**, review [Privacy and security](#privacy-and-security). Usage checks start automatically. The launcher passes `--auto` to OpenCode for new and resumed sessions, which can allow actions without a confirmation prompt. Use it only in projects you trust.

```sh
./build.sh
open "AI CLI Launcher.app"
```

To try it, choose your projects folder from the gear menu, select a project, and click a CLI. Allow Terminal automation if macOS prompts you. The launcher stays in the menu bar when you close its window.

`./build.sh` builds an ad-hoc signed app for your Mac's architecture in this folder. `./build.sh --install` also copies it to `~/Applications`, replacing the copy there. Quit the running copy before you open a rebuilt one.

To uninstall, quit the launcher and delete the app bundle. If you installed the optional command-line tools, remove only the symlinks pointing to this checkout before deleting it.

The launcher appears when the app starts. Reopen it from the stacked play icon in the menu bar or by opening the app again. Closing the window keeps the menu bar icon. Choose **Quit AI CLI Launcher** in the gear menu to exit.

## Projects

AI CLI Launcher lists the visible first-level folders of your projects folder, including worktrees, and refreshes when its window becomes active. Until you choose a folder, it uses the first of `~/Developer`, `~/Projects`, `~/Code`, `~/src` or `~/GitHub` that exists, or your home folder. Use the gear menu to change the projects folder or refresh it. If the folder is in Desktop or Documents, allow access when macOS asks.

Click a project name to select it, or type part of its name and use ↑ or ↓ to select a match. Tab moves between controls. Click **Claude**, **Codex**, or **OpenCode** beside the name to start that CLI in the project's folder using its selected command.

Right-click or Control-click a project row to **Rename…**, **Open in Finder**, or **Copy Path**. Finder opens the project folder itself. Copy Path puts its full path on the clipboard as plain text.

Click the **folder with a plus** beside Settings to create a project folder in the current projects folder. Select a project and click the **pencil** to rename its folder on disk. AI CLI Launcher keeps its star, highlight, recent activity, CLI choices, and session pins under the new name. A CLI that indexes conversations by working directory may still list earlier conversations under the old path.

The first launch opens a native tab in the front Terminal window, or opens a window if needed. Further launches, including resumed sessions, open beside the tabs AI CLI Launcher started. If macOS asks, allow AI CLI Launcher to control Terminal. You can change this in **System Settings → Privacy & Security → Automation**. Older Terminal versions that lack the new-tab scripting command open the session in a window.

AI CLI Launcher reports the selected project's directory to Terminal before starting the CLI. The window title and tab label can then show the project alongside the CLI's own title. Terminal's **Settings → Profiles → Window** and **Tab** panes control how the directory appears.

To direct new tabs to a particular window, bring that Terminal window forward, return to AI CLI Launcher, and choose **Settings → Terminal Window → Use Front Terminal Window**. The selection carries across launcher restarts while that Terminal group is available. To switch windows, repeat these steps or choose **Automatic**.

For projects with open tabs, click **1 open tab** beneath the name to return directly, or click the count to choose a CLI when several tabs are open. **⌘J** does the same for the selected project. The list remembers tabs launched by AI CLI Launcher while Terminal keeps them open, including across launcher restarts. Each entry shows its CLI and terminal device so you can distinguish two sessions of the same CLI.

Click the star to move a project into the starred group at the top of the list, including in search results. Click it again to return the project to the unstarred group. **Starred** shows only starred projects. **Recent** shows projects launched through this app, with the most recently opened first within each group.

To color-code work, click the tag icon beside a project's star and choose a highlight color. The row keeps its color in every tab and in search results. Choose **No Highlight** to clear it.

Use **Color** beside **Recent** to filter within the current view or search. Choose **Name Highlight Colors…** to give the colors names such as "Client work" or "Personal". Clearing a name restores the original color name. **All Colors** clears the filter.

## Keyboard shortcuts

While AI CLI Launcher is running, press **⌃⌥⌘M** from any app to bring the launcher forward and focus its search field. Press **⌘,** or choose **Keyboard Shortcuts…** from the gear menu to see and customize every launcher command. Click a binding and press new keys. The × beside it disables that shortcut. **Restore Defaults** returns all bindings to their original values. Changes apply immediately and persist across launches.

| Action | Default shortcut |
| --- | --- |
| Find a project | ⌘F |
| Create / rename a project folder | ⇧⌘N / ⌥⌘R |
| Select the previous / next project | ↑ / ↓ |
| Launch Claude / Codex / OpenCode | ⌘1 / ⌘2 / ⌘3 |
| Return to the selected project's open Terminal tab | ⌘J |
| Resume the selected project's last CLI | ⇧⌘R |
| Choose a Claude / Codex session | ⌃⌘1 / ⌃⌘2 |
| Pin a session / toggle project star | ⇧⌘P / ⌘D |
| All / Starred / Recent | ⌥⌘1 / ⌥⌘2 / ⌥⌘3 |
| Refresh / change projects folder | ⌘R / ⇧⌘O |
| Open AI Usage | ⌘U |
| Clear search, then close the launcher | Esc |

The Edit and Window menus also provide standard macOS shortcuts for editing text, closing (⌘W), minimizing (⌘M), and full screen (⌃⌘F). Hide (⌘H) or quit (⌘Q) from the application menu.

## Sessions

Open the **…** menu beside a project and select a CLI. Choose **New session**, **Resume latest**, or (for Claude Code and Codex) **Choose session…**. Click the CLI button in the dialog to open Terminal with that session action. The **Resume** button, saved session pins, and session shortcuts use the same dialog.

> **Note:** AI CLI Launcher starts and resumes OpenCode with `--auto`. OpenCode then approves permission requests automatically unless its configuration explicitly denies them.

After launching a CLI, the **Resume** button beside that project uses the most recently launched CLI and its selected command. For a particular conversation, choose **Pin a session…**, enter a name and its existing Codex or Claude session UUID, and select its CLI. The pin remembers the command selected for that CLI at the time of saving. Use the named **Resume** item in the project menu to reopen it. **Remove pin** removes the shortcut.

### Several accounts per CLI

If you use more than one account of a CLI, give each one a numbered wrapper script in `~/.local/bin`, named `claude-1` to `claude-8` or `codex-1` to `codex-8`:

```zsh
#!/bin/zsh
# ~/.local/bin/claude-2
exec env CLAUDE_CONFIG_DIR="$HOME/.claude-2" claude "$@"
```

```zsh
#!/bin/zsh
# ~/.local/bin/codex-2
exec env CODEX_HOME="$HOME/.codex-2" codex "$@"
```

Make them executable (`chmod +x`). AI CLI Launcher finds them when it starts and adds them under **Command** in that CLI's menu. Select the matching command before you start or resume a session. The choice is remembered per project and CLI. The standard command follows your normal shell setup, including a picker function like the one in [Account pickers](#account-pickers-optional). History availability depends on the selected account and its local data.

## AI Usage

Click the **bar chart** beside the new-folder button, press **⌘U**, or choose **Window → AI Usage**. Each CLI gets a card with one row per account: how much of the weekly limit is used (the tick marks an even pace through the week), the time until it resets, sign-in status, plan, and local token totals. It covers Claude Code, Codex CLI, Grok Build, and the Antigravity CLI (`agy`).

![AI Usage showing weekly limits, reset times and the next account for Claude Code and Codex CLI](screenshots/usage.png)

AI CLI Launcher fetches usage when it starts and then once an hour. Click **Refresh** or press **⌘R** in the window to fetch now. **Compact** (⌘1) shrinks the window to the meters, and **Pin** (⌘T) keeps it above other windows.

A row whose account has signed out shows **Re-login in Terminal**. It opens a Terminal tab that signs that account in again, for example `env CLAUDE_CONFIG_DIR=… claude auth login --claudeai` or `env CODEX_HOME=… codex login --device-auth`. When you return to the window, it fetches again.

With two or more Claude Code or Codex accounts, the card also shows which account the [account picker](#account-pickers-optional) would choose next.

Without configuration, AI Usage shows each CLI's default account when its folder exists (`~/.claude`, `~/.codex`, `~/.grok`) and `agy` when it is on your PATH. To list several accounts, see [Configuration](#configuration).

Starting with 0.1.1, the launcher always uses its bundled dashboard so an older command-line installation cannot hide **Re-login**. Rebuild and reopen the app to upgrade. If you previously defined accounts in a custom script, list them in `~/.config/aiuse/config.json` instead. Standalone tools are unchanged.

## aiuse on the command line

[`aiuse/`](aiuse) holds the AI Usage data collector and its tools. They need only `python3`, with no packages, except the window, which needs PyObjC.

| Tool | What it does |
| --- | --- |
| `aiuse` | Opens the AI Usage window on its own (`aiuse-gui`). Needs `python3 -m pip install pyobjc-framework-WebKit`. |
| `aiuse --term`, `ai-usage-dashboard` | The same data as a table in the terminal, refreshed every 10 seconds. `--once` prints it once. |
| `claude-pick`, `codex-pick` | Choose which account a bare `claude` or `codex` runs as. `--status` shows every account. |

To put them on your PATH, link them into `~/.local/bin`:

```sh
aiuse/install.sh            # or: aiuse/install.sh /another/bin
```

The links point into this folder, so `git pull` updates them. The installer leaves existing files with the same names alone.

### Configuration

Copy [`aiuse/config.example.json`](aiuse/config.example.json) to `~/.config/aiuse/config.json` (or set `AIUSE_CONFIG`) and list your accounts. The app, the dashboard, and both pickers read it.

```json
{
  "claude": { "claude-1": null, "claude-2": "~/.claude-2" },
  "codex":  { "codex-1": "~/.codex", "codex-2": "~/.codex-2" },
  "grok":   { "grok": "~/.grok" },
  "agy": true,
  "codex_pick_plans": null
}
```

| Key | Meaning |
| --- | --- |
| `claude` | Account name → its `CLAUDE_CONFIG_DIR`. `null` is the default account (`~/.claude`). Don't write `"~/.claude"` for it: Claude Code keeps a separate Keychain entry whenever `CLAUDE_CONFIG_DIR` is set. |
| `codex` | Account name → its `CODEX_HOME` (the folder with `auth.json` and `sessions/`). |
| `grok` | Account name → its Grok Build home. |
| `agy` | Show the Antigravity CLI quota. Default: when `agy` is on your PATH. |
| `codex_pick_plans` | ChatGPT plans `codex-pick` may choose, such as `["pro"]`. Default: any plan. |

A key you leave out uses the CLI's default location when it exists. Use `{}` to hide a CLI. Account names are free-form. Matching them to your wrapper names (`claude-2`) keeps the app and the pickers consistent.

### Account pickers (optional)

`claude-pick` and `codex-pick` choose the account with the most spare weekly quota per day left before its reset, so quota that would expire unused gets spent first. They avoid accounts at 95% or more. Accounts with less than 20% left are used only when no other account qualifies. Resuming a session picks the account that owns it. Management subcommands such as `auth`, `login` or `mcp` aren't routed: Claude Code uses the first account in the config, and Codex runs as plain `codex`.

To make a bare `claude` or `codex` in interactive shells use them, add these functions to `~/.zshrc` after installing the tools:

```zsh
claude() {
  if [[ -n ${CLAUDE_CONFIG_DIR-} || ! -o interactive ]]; then command claude "$@"; return; fi
  local pick=$(claude-pick "$@")
  if [[ $pick == *$'\t'?* ]]; then CLAUDE_CONFIG_DIR=${pick#*$'\t'} command claude "$@"
  else command claude "$@"; fi
}

codex() {
  if [[ -n ${CODEX_HOME-} || ! -o interactive ]]; then command codex "$@"; return; fi
  local pick=$(codex-pick "$@")
  if [[ $pick == *$'\t'?* ]]; then CODEX_HOME=${pick#*$'\t'} command codex "$@"
  else command codex "$@"; fi
}
```

## Privacy and security

- The app checks usage at startup and hourly, even with the usage window closed. It reads local CLI settings, session logs and databases for account details and usage totals. It may run CLI commands and contact Anthropic, OpenAI and Grok. Antigravity usage comes from `agy`.
- Usage requests rely on existing CLI sign-ins, including Claude Code credentials in macOS Keychain and local Codex and Grok authentication files. Never put credentials in the example config or share your local config, logs, caches or raw dashboard output.
- Provider endpoints are undocumented. Results can be missing or stale. Check the source and timestamp before relying on a number. Cost estimates are approximate.
- When Claude credentials expire, the picker may invoke Claude Code with a placeholder model to trigger a refresh.
- The bundled dashboard supplies the Terminal commands behind **Re-login**. The launcher does not load `~/.local/bin/ai-usage-dashboard`.
- Hide email addresses, account labels, project paths and session names before sharing screenshots or filing issues.

AI CLI Launcher stores project preferences, recent launch times, and session pins in macOS UserDefaults under `com.github.r14084.AICLILauncher`. The CLIs keep their own conversation history. The usage tools cache their last results in `~/.cache` (`claude-pick.json`, `codex-pick.json`, `agy-usage.json`, and the `aiuse-gui` window state). Treat these files as private.

## License

[MIT](LICENSE)
