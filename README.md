# podmem

A [SwiftBar](https://github.com/swiftbar/SwiftBar) plugin that shows the memory use of your Podman machine (the Linux VM) in the macOS menu bar, styled to match [Stats](https://github.com/exelban/stats)' widgets.

![podmem in the menu bar next to Stats](demo.png)

Your Mac only sees the VM as one process; podmem shows what happens *inside* it. The value turns yellow at 75% and red at 90% (with one notification). The dropdown shows used/total memory, zram swap and memory pressure. It uses a single persistent SSH session to the VM.

## Install

```sh
brew install --cask swiftbar   # on first launch, pick a plugin folder, e.g. ~/SwiftBar
mkdir -p ~/SwiftBar && cd ~/SwiftBar
git clone <repo-url> podmem && cat podmem/.swiftbarignore >> .swiftbarignore
```

SwiftBar picks up new plugins automatically; if it doesn't, quit and reopen SwiftBar. On macOS 26, if nothing appears, enable SwiftBar under **System Settings → Menu Bar**.

Requires a running Podman machine and a recent SwiftBar (`brew upgrade --cask swiftbar` if the item blanks between updates).

## Configure

Edit the settings block at the top of `podmem.sh`: `INTERVAL`, `LABEL`, `YELLOW`, `RED`, `NOTIFY`, `MACHINE` and the colors. Keep the file name without a refresh interval; it is a streaming plugin.

## Troubleshooting

- **Shows `off`:** the Podman machine isn't running; run `podman machine start`.
- **`podman` not found:** add its location (`which podman`) to the `PATH` line in the script.
- **Plain text instead of the meter:** image rendering failed; test with
  `osascript -l JavaScript ~/Library/Caches/podmem/render.js VM 74% 000000 FFFFFF /tmp/l.png /tmp/d.png`
