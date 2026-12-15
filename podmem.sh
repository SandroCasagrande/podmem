#!/bin/bash
# <xbar.title>Podman VM memory</xbar.title>
# <xbar.desc>Stacked menu-bar meter for the Podman machine's memory, streamed over one SSH session.</xbar.desc>
# <swiftbar.type>streamable</swiftbar.type>
# <swiftbar.useTrailingStreamSeparator>true</swiftbar.useTrailingStreamSeparator>
# <swiftbar.hideRunInTerminal>true</swiftbar.hideRunInTerminal>
# <swiftbar.hideLastUpdated>true</swiftbar.hideLastUpdated>
# <swiftbar.hideDisablePlugin>true</swiftbar.hideDisablePlugin>
# <swiftbar.hideSwiftBar>true</swiftbar.hideSwiftBar>

export PATH="/opt/homebrew/bin:/opt/podman/bin:/usr/local/bin:$PATH"

# ---- settings ---------------------------------------------------------------
INTERVAL=5        # seconds between samples
LABEL="🦭MEM"      # top line; any short text or an emoji, e.g. "🦭"
YELLOW=75         # used % at which the value turns yellow
RED=90            # used % at which it turns red (and you get one notification)
NOTIFY=1          # 0 = no notification when entering red
MACHINE=""        # empty = default machine
# colors: light menu bar / dark menu bar
C_NORMAL="000000/FFFFFF"
C_YELLOW="B07D00/FFD60A"
C_RED="D70015/FF453A"
# -----------------------------------------------------------------------------

CACHE="$HOME/Library/Caches/podmem"
mkdir -p "$CACHE"
RENDERER="$CACHE/render.js"

# Draws two centered lines (small label, larger value) into a 2x PNG for the menu bar.
# Uses macOS's built-in JavaScript-for-Automation bridge to AppKit; no extra installs.
cat > "$RENDERER" <<'JS'
ObjC.import('AppKit');
function color(hex) {
  const n = parseInt(hex, 16);
  return $.NSColor.colorWithSRGBRedGreenBlueAlpha(((n >> 16) & 255) / 255, ((n >> 8) & 255) / 255, (n & 255) / 255, 1);
}
function draw(label, value, hex, out) {
  const W = 34, H = 22, S = 2;
  const rep = $.NSBitmapImageRep.alloc.initWithBitmapDataPlanesPixelsWidePixelsHighBitsPerSampleSamplesPerPixelHasAlphaIsPlanarColorSpaceNameBytesPerRowBitsPerPixel(
    null, W * S, H * S, 8, 4, true, false, 'NSDeviceRGBColorSpace', 0, 0);
  rep.setSize($.NSMakeSize(W, H));               // 144 dpi -> sharp on Retina
  $.NSGraphicsContext.saveGraphicsState;
  $.NSGraphicsContext.setCurrentContext($.NSGraphicsContext.graphicsContextWithBitmapImageRep(rep));
  const c = color(hex);
  const attrs = (font) => $.NSDictionary.dictionaryWithObjectsForKeys(
    $([font, c]), $(['NSFont', 'NSColor']));
  // Right-aligned like Stats' widgets; positioned by measured width because
  // NSTextAlignment values differ between Intel and Apple Silicon in JXA.
  const right = (text, a, y, h) => {
    const w = $(text).sizeWithAttributes(a).width;
    $(text).drawInRectWithAttributes($.NSMakeRect(W - w, y, w + 1, h), a);
  };
  // Stats' look: small light label over a regular-weight value.
  right(label, attrs($.NSFont.systemFontOfSizeWeight(7, -0.4)), 11, 10);
  right(value, attrs($.NSFont.monospacedDigitSystemFontOfSizeWeight(12, 0)), 0, 15);
  $.NSGraphicsContext.restoreGraphicsState;
  rep.representationUsingTypeProperties(4, $()).writeToFileAtomically(out, true);  // 4 = PNG
}
function run(argv) {   // label value lightHex darkHex outLight outDark
  draw(argv[0], argv[1], argv[2], argv[4]);
  draw(argv[0], argv[1], argv[3], argv[5]);
}
JS

# Prints "lightB64,darkB64" for a value text/level, rendering it only the first time.
image_for() {   # value level
  local value=$1 level=$2 f colors
  f="$CACHE/${level}-${value}.b64"
  if [ ! -s "$f" ]; then
    case $level in y) colors=$C_YELLOW ;; r) colors=$C_RED ;; *) colors=$C_NORMAL ;; esac
    osascript -l JavaScript "$RENDERER" "$LABEL" "$value" "${colors%/*}" "${colors#*/}" \
      "$CACHE/l.png" "$CACHE/d.png" >/dev/null 2>&1 || return 1
    printf '%s,%s' "$(base64 -i "$CACHE/l.png" | tr -d '\n')" "$(base64 -i "$CACHE/d.png" | tr -d '\n')" > "$f"
  fi
  IFS= read -r REPLY < "$f"          # builtin read: no process per update
  printf '%s' "$REPLY"
}

# Invalidate cached images when the label or colors change.
SIG="v2|$LABEL|$C_NORMAL|$C_YELLOW|$C_RED"   # bump v2 when the renderer's look changes
if [ "$(cat "$CACHE/.sig" 2>/dev/null)" != "$SIG" ]; then
  rm -f "$CACHE"/*.b64; printf '%s' "$SIG" > "$CACHE/.sig"
fi

# Dropdown lines without an action are drawn greyed out (disabled); a no-op action keeps them in normal text color.
PLAIN=" | bash=/usr/bin/true terminal=false"

notify() {
  osascript -e "display notification \"$1\" with title \"Podman machine\"" >/dev/null 2>&1 &
}

last=""; prev_level=n
render() {   # used swapMiB psi totalMiB swapTotalMiB
  local used=$1 swap=$2 psi=$3 total=$4 stotal=$5 level=n img
  [ "$used" -ge "$YELLOW" ] && level=y
  [ "$used" -ge "$RED" ] && level=r
  if [ "$NOTIFY" = 1 ] && [ "$level" = r ] && [ "$prev_level" != r ]; then
    notify "Memory at ${used}% (swap ${swap} MiB)"
  fi
  prev_level=$level

  # Skip the redraw entirely when nothing visible changed.
  [ "$used $swap $psi" = "$last" ] && return
  last="$used $swap $psi"

  local head
  if img=$(image_for "${used}%" "$level"); then
    head=" | image=$img"
  else
    head="$LABEL ${used}%"             # fallback if rendering fails
  fi
  # Whole update in one write, separator last: SwiftBar swaps it in atomically (no blank frame).
  local swapline="n/a"
  [ "$stotal" -gt 0 ] 2>/dev/null && swapline="$((swap * 100 / stotal))% of $stotal MiB"
  [ "$psi" != n/a ] && psi="$psi%"
  printf '%s\n---\nMemory used: %s%% of %s MiB%s\nSwap (zram) used: %s%s\nMemory pressure avg10: %s%s\n~~~\n' \
    "$head" "$used" "$total" "$PLAIN" "$swapline" "$PLAIN" "$psi" "$PLAIN"
}

status() {   # value detail  (value shown in the meter, e.g. "off")
  local img head="$LABEL $1"
  img=$(image_for "$1" n) && head=" | image=$img"
  printf '%s\n---\n%s%s\n~~~\n' "$head" "$2" "$PLAIN"
}

while :; do
  info=$(podman machine inspect $MACHINE \
    --format '{{.State}} {{.SSHConfig.Port}} {{.SSHConfig.RemoteUsername}} {{.SSHConfig.IdentityPath}}' 2>/dev/null)
  read -r mstate port user key <<<"$info"

  if [ "$mstate" != "running" ]; then
    status off "Podman machine is ${mstate:-not found}"
    last=""; sleep 10; continue
  fi

  # One long-lived SSH session; the sampling loop runs inside the VM.
  ssh -T -i "$key" -p "$port" \
      -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR \
      -o ServerAliveInterval=5 -o ServerAliveCountMax=2 -o BatchMode=yes \
      "$user@127.0.0.1" sh -s -- "$INTERVAL" <<'REMOTE' |
while :; do
  awk '
    /^MemTotal:/     {t=$2}
    /^MemAvailable:/ {a=$2}
    /^SwapTotal:/    {st=$2}
    /^SwapFree:/     {sf=$2}
    /^some /         {split($2,x,"="); p=x[2]}
    END { printf "%d %d %s %d %d\n", (t-a)*100/t, (st-sf)/1024, (p==""?"n/a":sprintf("%.0f",p)), t/1024, st/1024 }
  ' /proc/meminfo /proc/pressure/memory 2>/dev/null
  sleep "$1"
done
REMOTE
  while read -r used swap psi total stotal; do
    render "$used" "$swap" "$psi" "$total" "$stotal"
  done

  status "…" "Reconnecting to Podman machine"
  last=""; sleep 3
done