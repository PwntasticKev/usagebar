# UsageBar

A tiny always-visible macOS widget that shows how much of your **weekly Claude and Codex allowance** you have left. It sits in the bottom-left corner of your main display, beside the Dock, and expands on hover to show 7-day token, cost, and session stats.

<p>
  <img src="docs/compact.png" alt="Compact bar" width="426">
</p>
<p>
  <img src="docs/expanded.png" alt="Expanded on hover" width="426">
</p>

<sub>Screenshots use sample data.</sub>

## What it shows

**Always visible (compact bar)**

- One bar per tool, battery-style: the fill is the share of the weekly limit you have **left**.
- The white tick marks an even pace through the week. Fill left of the tick means you're using it faster than the week is passing.
- A dim countdown to the next weekly reset. Bars turn red at 10% left or less.
- One row per computer: CPU, memory, temperature and free disk space. CPU and memory turn amber at 70% and red at 90%; temperature turns amber at 90° and red at 100°; disk space turns amber under 60 GB and red under 25 GB.
  - Your Mac (laptop icon). The temperature is the hottest sensor on the chip (Apple Silicon).
  - Optional: a Windows PC (server icon), read over SSH. See [Add a second computer](#add-a-second-computer).

**On hover** (rest the pointer on it for a moment, or click)

- Each computer: a one-word status, CPU over the last 15 minutes, and the busiest apps
- On the second computer, how many GitHub Actions runners are busy, and for how long
- Whether your Claude and Codex limits will last until they reset at this week's pace, or when they'll run out
- This week's estimated API-equivalent cost, tokens, sessions, a daily chart and the top models
- Disk space on each computer, and how fast the Mac's is filling. Optional: if a cleanup job logs to `~/Library/Logs/storage-janitor.log` (LaunchAgent `local.storage-janitor`), its last run is shown, and the right-click menu gets "Run Storage Janitor Now"

**On a small screen** (main display under 1600 points wide, such as a laptop), the bar shows icons and numbers without bars, and the panel shows a line or two for each item.

<img src="docs/small.png" alt="Small-screen versions" width="700">

## Requirements

- macOS 14 (Sonoma) or later
- Xcode Command Line Tools (`xcode-select --install`) to build
- Signed in to [Claude Code](https://claude.com/claude-code) and/or the [Codex CLI](https://github.com/openai/codex) on the same Mac

Either tool is optional. A tool you don't use just shows as unavailable.

## Install

```bash
git clone https://github.com/PwntasticKev/usagebar.git
cd usagebar
./scripts/install.sh
```

This builds `UsageBar.app`, copies it to `/Applications`, and registers a LaunchAgent so it starts at login.

**Uninstall:** `./scripts/uninstall.sh`

**Build only (no install):** `./scripts/build.sh` puts the app in `./build/UsageBar.app`.

### Prebuilt download

Each [release](https://github.com/PwntasticKev/usagebar/releases) has a zipped Apple Silicon build. It's ad-hoc signed, not notarized, so macOS will block it on first launch. After unzipping and moving it to `/Applications`, run:

```bash
xattr -dr com.apple.quarantine /Applications/UsageBar.app
open /Applications/UsageBar.app
```

Building from source avoids this step.

## Using it

- **Hover** for 0.7 seconds to expand, or **click** to expand at once. Move away to collapse. To change the wait: `defaults write io.github.pwntastickev.usagebar hoverDelay -float 1`.
- In the panel, click a limit to open its usage page, or "This Mac" to open Activity Monitor.
- **Right-click** for: Refresh Now, Open Claude Usage, Open Codex Usage, Quit.
- It lives on **one desktop** (Space) of your main display and doesn't follow you when you swipe. To move it to the desktop you're on, open `UsageBar` from Applications again.
- It stays hidden over full-screen apps.
- It never covers the Dock. As the Dock grows, the widget gives up its reset countdowns, then its bars, then the CPU, memory and temperature icons. If there's still no room, it moves above the Dock.

## Add a second computer

UsageBar can show a Windows PC you can already reach with `ssh user@host` using a key (no password prompt):

```bash
defaults write io.github.pwntastickev.usagebar remoteHost user@host
defaults write io.github.pwntastickev.usagebar remoteName "My PC"   # optional
launchctl kickstart -k gui/$(id -u)/io.github.pwntastickev.usagebar
```

It installs nothing on the PC. One SSH connection runs a small read-only PowerShell loop that sends a reading every 4 seconds and stops when the connection closes. If WSL is running, it also lists busy apps and GitHub Actions runners there every 20 seconds or so. CPU includes work inside WSL and Hyper-V. The temperature is the PC's ACPI thermal zone, which not every PC reports. After 20 seconds without a reading the row says "Offline", and it keeps trying to reconnect.

To remove it: `defaults delete io.github.pwntastickev.usagebar remoteHost`, then the same `launchctl` command.

## How it works, and what it touches

UsageBar stores no credentials of its own, and sends nothing anywhere except the official usage endpoints below and, if you set one up, your own second computer.

| Data | Source | Access |
|---|---|---|
| Claude weekly limit | Claude Code's OAuth token in your login Keychain (`Claude Code-credentials`), sent only to `api.anthropic.com` | read-only |
| Codex weekly limit | `~/.codex/auth.json`, sent only to `chatgpt.com` | read-only |
| Codex limit (offline fallback) | latest `rate_limits` entry in `~/.codex/sessions` | read-only |
| Token, cost, and session stats | local session logs in `~/.claude/projects` and `~/.codex/sessions` | read-only, never uploaded |
| Chip temperature | the die sensors, through an undocumented IOKit call | read-only |
| Second computer (optional) | Windows performance counters, over your own SSH login | read-only |
| Model prices | the [LiteLLM price list](https://github.com/BerriAI/litellm), cached in `~/Library/Caches/UsageBar` | public download |

- **Refresh timing.** Limits refresh every 60 seconds and after wake from sleep. Stats are rescanned every 5 minutes; after the first scan, only newly appended log lines are read.
- **Undocumented endpoints.** The two limit endpoints are the same ones the Claude and ChatGPT settings pages use. They aren't public APIs and could change.
- **Expired logins.** If a login expires, the bar keeps the last value and shows a ⚠︎. Running `claude` or opening Codex once refreshes it.
- **Cost is an estimate.** It's what the same tokens would cost at API list prices, not what your subscription charges you.

## Project layout

```
Sources/
  main.swift, AppDelegate.swift    app lifecycle, hover/expand, menu
  FloatingPanel.swift              borderless panel pinned to the corner
  BarView.swift, DetailView.swift  SwiftUI views
  ClaudeProvider.swift             Claude weekly limit
  CodexProvider.swift              Codex weekly limit
  CodexLogReader.swift             Codex offline fallback
  LogScanner.swift                 incremental JSONL log scanning
  LogLineParsers.swift             Claude/Codex log line parsing
  JSONLReader.swift                fast line reader
  StatsAggregator.swift            7-day rollups
  PricingTable.swift               LiteLLM price lookup
  TemperatureReader.swift          chip temperature
  SystemView.swift                 computer rows (CPU, memory, temperature)
  MachineDetail.swift              computers in the hover panel
  ActivityStore.swift              busiest apps on this Mac
  LimitOutlook.swift               will a limit last the week
  RemoteScript.swift               what runs on the second computer
  RemoteReader.swift, RemoteStore.swift   second computer over SSH
scripts/
  build.sh, install.sh, uninstall.sh, make-icon.swift
```

## License

MIT
