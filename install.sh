#!/usr/bin/env bash
# Install opencode, Cline CLI and Bun built for old x86-64 CPUs (Core 2, Pentium Dual-Core, Celeron, Athlon 64 X2,
# Phenom II, ...), and make the Antigravity CLI usable on them.
#
#   curl -fsSL https://raw.githubusercontent.com/Ulmaria/legacy-cpu-agents/main/install.sh | bash
#   curl -fsSL .../install.sh | bash -s -- opencode cline      # only some of: bun opencode cline agy
#
# Installs into ~/.local/bin (override with LEGACY_BIN_DIR). Any x86_64 Linux with glibc 2.17+: Debian/Ubuntu/Mint,
# Arch, Fedora and openSUSE get QEMU (for agy) from their package manager when it is needed.
set -euo pipefail

REPO=Ulmaria/legacy-cpu-agents
BIN=${LEGACY_BIN_DIR:-$HOME/.local/bin}
SHARE=${LEGACY_SHARE_DIR:-$HOME/.local/share/legacy-cpu-agents}
tools=("$@")
[ ${#tools[@]} -gt 0 ] || tools=(bun opencode cline agy)

# Everything the user sees. On a terminal: colours, a progress bar for each download and a spinner with the seconds
# so far for each slow step, so it never looks stuck. In a pipe or a log: the same lines, plain.
tty=0; [ -t 1 ] && [ -t 2 ] && [ "${TERM:-dumb}" != dumb ] && tty=1
if [ $tty = 1 ] && [ -z "${NO_COLOR:-}" ]; then B=$'\033[1m' D=$'\033[2m' G=$'\033[32m' Y=$'\033[33m' R=$'\033[31m' N=$'\033[0m'
else B='' D='' G='' Y='' R='' N=''
fi
case "${LC_ALL:-${LC_CTYPE:-${LANG:-}}}" in *[Uu][Tt][Ff]-8* | *[Uu][Tt][Ff]8*) OK=✓ ;; *) OK=ok ;; esac
start=$SECONDS

say() { printf '%s==>%s %s\n' "$B" "$N" "$*"; }
info() { printf '    %s\n' "$*"; }
ok() { printf '    %s%s%s %s\n' "$G" "$OK" "$N" "$*"; }
warn() { printf '%swarning:%s %s\n' "$Y" "$N" "$*" >&2; }
die() { printf '%serror:%s %s\n' "$R" "$N" "$*" >&2; exit 1; }
# short <path>: the path as the user would type it (~/.local/bin).
short() { case "$1" in "$HOME"/*) printf '~%s' "${1#"$HOME"}" ;; *) printf '%s' "$1" ;; esac; }
# step <title>: heading of the next tool, numbered: [2/4] opencode
step_n=0
step() { step_n=$((step_n + 1)); printf '\n%s[%d/%d] %s%s\n' "$B" "$step_n" "${#tools[@]}" "$*" "$N"; }

# spin <message> <command...>: run the command while showing the message, a spinner and the seconds so far.
# Its output goes to $tmp/out; the caller shows it if the command fails (see fail).
spin() {
  local msg=$1; shift
  if [ $tty = 0 ]; then
    info "$msg..."
    "$@" >"$tmp/out" 2>&1 </dev/null
    return
  fi
  "$@" >"$tmp/out" 2>&1 </dev/null &
  local pid=$! i=0 t0=$SECONDS frames='|/-\'
  while kill -0 "$pid" 2>/dev/null; do
    printf '\r    %s%s%s %s %s(%ds)%s ' "$B" "${frames:i++%4:1}" "$N" "$msg" "$D" $((SECONDS - t0)) "$N"
    sleep 0.2
  done
  printf '\r\033[K'
  wait "$pid"
}
# fail <message>: show what the last spin command printed, then stop.
fail() { sed 's/^/    | /' "$tmp/out" >&2 || true; die "$*"; }

# get <url> <file>: download, with curl's progress bar on a terminal.
get() {
  if [ $tty = 1 ]; then curl -fL --retry 3 --progress-bar -o "$2" "$1"
  else curl -fsSL --retry 3 -o "$2" "$1"
  fi
}
# asset_mb <releases json> <tag> <asset>: " (48 MB)", or nothing if the size isn't there.
asset_mb() {
  awk -v tag="\"$2\"" -v name="\"$3\"" '
    /"tag_name":/ { rel = index($0, tag) > 0 }
    rel && /"name":/ && index($0, name) { want = 1 }
    want && /"size":/ { gsub(/[^0-9]/, ""); printf " (%.0f MB)", $0 / 1048576; exit }' "$1" 2>/dev/null || true
}

# Install packages with whichever package manager this distro has. <pacman name> <apt name> <dnf name> <zypper name>
pkg_install() {
  if command -v pacman >/dev/null; then
    # A stale package database names versions the mirrors have already deleted (404s). pacman still
    # succeeds if one mirror has the file, so hide that noise; if none has it, sync and upgrade
    # (Arch doesn't support -Sy without -u: a partial upgrade can break the system).
    sudo pacman -S --needed --noconfirm "$1" 2>/dev/null || {
      info "pacman's package database is out of date; running a full system upgrade (pacman -Syu) to get $1"
      sudo pacman -Syu --needed --noconfirm "$1"
    }
  elif command -v apt-get >/dev/null; then sudo apt-get update && sudo apt-get install -y "$2"
  elif command -v dnf >/dev/null; then sudo dnf install -y "$3"
  elif command -v zypper >/dev/null; then sudo zypper --non-interactive install "$4"
  else return 1
  fi
}

[ "$(uname -s)" = Linux ] || die "this installer is for Linux"
[ "$(uname -m)" = x86_64 ] || die "needs a 64-bit x86 CPU and a 64-bit (amd64) Linux; found $(uname -m)"
command -v curl >/dev/null || die "install curl first (Arch: sudo pacman -S curl; Debian/Ubuntu: sudo apt-get install curl)"
command -v tar >/dev/null || die "install tar first"

flags=$(grep -m1 '^flags' /proc/cpuinfo || true)
model=$(grep -m1 '^model name' /proc/cpuinfo | cut -d: -f2- | sed 's/^ *//' || true)
missing=""
for f in ssse3 sse4_1 sse4_2 popcnt avx avx2; do grep -qw "$f" <<<"$flags" || missing="$missing $f"; done
for i in "${!tools[@]}"; do
  case "${tools[$i]}" in
    antigravity) tools[i]=agy ;;
    bun | opencode | cline | agy) ;;
    *) die "unknown tool '${tools[$i]}' (choose from: bun opencode cline agy)" ;;
  esac
done
say "Installing old-CPU builds of: ${tools[*]}"
info "CPU:        ${model:-unknown}"
info "CPU lacks: ${missing:- nothing relevant (the official builds would work here too)}"
info "into:       $(short "$BIN")"
grep -qw cx16 <<<"$flags" || warn "this CPU has no CMPXCHG16B; the legacy builds need it (every Core 2 / Athlon 64 X2 has it)"

mkdir -p "$BIN" "$SHARE"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# Newest release whose tag starts with $1 (the API lists releases newest first).
# The list is fetched once (prepare) and shared by every tool.
latest_tag() {
  grep -o "\"tag_name\": *\"$1[^\"]*\"" "$tmp/releases.json" | head -1 | cut -d'"' -f4
}

# fetch <tag> <asset> <sums asset>: download into $tmp and check its sha256 against the release's sums file.
fetch() {
  local base="https://github.com/$REPO/releases/download/$1"
  info "downloading $2$(asset_mb "$tmp/releases.json" "$1" "$2")"
  get "$base/$2" "$tmp/$2" || die "could not download $2; check the connection and run this again"
  if curl -fsSL -o "$tmp/$3" "$base/$3" 2>/dev/null; then
    (cd "$tmp" && grep " $2\$" "$3" | sha256sum -c --quiet -) || die "checksum mismatch for $2; run this again"
    ok "downloaded, checksum verified"
  else
    ok "downloaded"
  fi
}
# started <tool> <command...>: start the installed tool once, which proves it runs on this CPU, and note its version
# for the summary at the end.
installed=()
started() {
  local t=$1; shift
  spin "starting $t once to check it runs on this CPU" "$@" || fail "$t was installed but did not start"
  local v; v=$(grep -m1 . "$tmp/out" || true)
  ok "$t works${v:+: $v}"
  installed+=("$(printf '%-9s %s' "$t" "$v")")
}

# Each tool has a download_<tool> (run for all tools at once, see below) and an install_<tool> that uses the file.
download_bun() {
  local tag; tag=$(latest_tag bun-v) || true
  [ -n "$tag" ] || die "no legacy bun release found in $REPO"
  step "bun  ${D}$tag$N"
  fetch "$tag" bun-linux-x64-legacy.tgz SHA256SUMS
}
install_bun() {
  spin "unpacking" tar -xzf "$tmp/bun-linux-x64-legacy.tgz" -C "$tmp" || fail "could not unpack bun"
  install -m755 "$tmp/package/bin/bun" "$BIN/bun"
  ln -sf bun "$BIN/bunx"
  ok "installed $(short "$BIN/bun") and bunx"
  started bun "$BIN/bun" --version
}

download_opencode() {
  local tag; tag=$(latest_tag opencode-v) || true
  [ -n "$tag" ] || die "no legacy opencode release found in $REPO"
  step "opencode  ${D}$tag$N"
  fetch "$tag" opencode-linux-x64-legacy.tar.gz opencode-SHA256SUMS
}
install_opencode() {
  spin "unpacking" tar -xzf "$tmp/opencode-linux-x64-legacy.tar.gz" -C "$tmp" || fail "could not unpack opencode"
  install -m755 "$tmp/opencode" "$BIN/opencode"
  ok "installed $(short "$BIN/opencode")"
  started opencode "$BIN/opencode" --version
}

download_cline() {
  local tag; tag=$(latest_tag cline-v) || true
  [ -n "$tag" ] || die "no legacy cline release found in $REPO"
  step "cline  ${D}$tag$N"
  fetch "$tag" cline-linux-x64-legacy.tar.gz cline-SHA256SUMS
}
install_cline() {
  rm -rf "$SHARE/cline" && mkdir -p "$SHARE/cline"
  spin "unpacking" tar -xzf "$tmp/cline-linux-x64-legacy.tar.gz" -C "$SHARE/cline" || fail "could not unpack cline"
  ln -sf "$SHARE/cline/cli-linux-x64/bin/cline" "$BIN/cline"
  ok "installed $(short "$BIN/cline")"
  started cline "$BIN/cline" --version
}

# probe_rc <cmd...>: run it with no output and print its exit status (132 = SIGILL). On old CPUs agy is expected to
# crash here, and bash reports a crashed child ("Illegal instruction (core dumped)") on its own stderr, sometimes
# only after the command's redirections are gone. Run it in a subshell whose stderr is /dev/null for good: the
# report goes there, and the subshell itself exits normally, so this shell has nothing to report.
probe_rc() {
  (exec 2>/dev/null; "$@" >/dev/null </dev/null && echo 0 || echo $?)
}

# Antigravity CLI is closed source, so it cannot be rebuilt. If the official binary runs here, use it directly;
# if it dies with an illegal instruction (it needs SSE4.1/SSE4.2/POPCNT), run it through QEMU's user-mode
# emulator, which provides those instructions in software. The binary itself is the official, unmodified one.
download_agy() {
  local ver
  step "agy  ${D}Antigravity CLI, official build$N"
  spin "looking up the newest Antigravity CLI" curl -fsSL --retry 3 -o "$tmp/agy.json" \
    "https://api.github.com/repos/google-antigravity/antigravity-cli/releases/latest" ||
    fail "could not find the latest Antigravity CLI release (GitHub may be limiting this address: try again in a few minutes)"
  ver=$(grep -o '"tag_name": *"[^"]*"' "$tmp/agy.json" | head -1 | cut -d'"' -f4)
  [ -n "$ver" ] || die "could not find the latest Antigravity CLI release"
  info "downloading agy_cli_linux_x64.tar.gz $ver$(asset_mb "$tmp/agy.json" "$ver" agy_cli_linux_x64.tar.gz)"
  get "https://github.com/google-antigravity/antigravity-cli/releases/download/$ver/agy_cli_linux_x64.tar.gz" \
    "$tmp/agy.tar.gz" || die "could not download the Antigravity CLI; check the connection and run this again"
  ok "downloaded"
}
install_agy() {
  local dir=$SHARE/agy v
  rm -rf "$dir" && mkdir -p "$dir"
  spin "unpacking" tar -xzf "$tmp/agy.tar.gz" -C "$dir" || fail "could not unpack the Antigravity CLI"
  [ -x "$dir/antigravity" ] || die "unexpected Antigravity archive layout"
  [ -e "$BIN/agy" ] && [ ! -e "$BIN/agy.official-backup" ] && mv "$BIN/agy" "$BIN/agy.official-backup"

  local rc; rc=$(probe_rc "$dir/antigravity" --version)
  if [ $rc -eq 0 ]; then
    ln -sf "$dir/antigravity" "$BIN/agy"
    ok "installed $(short "$BIN/agy"); it runs natively on this CPU"
    installed+=("$(printf '%-9s %s' agy "$("$BIN/agy" --version 2>/dev/null | grep -m1 . || true)")")
  else
    # 132 = SIGILL, the expected result on old CPUs; anything else is unusual, so show it.
    if [ "$rc" -eq 132 ]; then info "agy will run through QEMU (normal on this CPU: the official build needs SSE4.1/SSE4.2)"
    else info "agy did not start natively (exit $rc); setting it up to run through QEMU"
    fi
    if ! command -v qemu-x86_64 >/dev/null; then
      info "installing QEMU with your package manager (sudo may ask for your password)"
      pkg_install qemu-user qemu-user qemu-user qemu-linux-user ||
        die "could not install QEMU; install your distro's qemu-user package (it provides qemu-x86_64) and run this again"
      ok "QEMU installed"
    fi
    cat >"$BIN/agy" <<EOF
#!/bin/sh
# Antigravity CLI through QEMU: the official binary needs SSE4.1/SSE4.2/POPCNT, which this CPU lacks.
exec qemu-x86_64 -cpu max "$dir/antigravity" "\$@"
EOF
    chmod +x "$BIN/agy"
    ok "installed $(short "$BIN/agy") (through QEMU; expect it to be slower than the others)"
    spin "starting agy once through QEMU (this one can take a minute)" "$BIN/agy" --version ||
      fail "agy did not start even under QEMU; please open an issue at https://github.com/$REPO"
    v=$(grep -m1 . "$tmp/out" || true)
    ok "agy works${v:+: $v}"
    installed+=("$(printf '%-9s %s' agy "$v")")
  fi
}

# GitHub limits anonymous API calls per address (shared addresses run out); a token in GITHUB_TOKEN lifts that.
auth=()
[ -z "${GITHUB_TOKEN:-}" ] || auth=(-H "Authorization: Bearer $GITHUB_TOKEN")
echo
spin "looking up the newest builds" curl -fsSL --retry 3 ${auth[@]+"${auth[@]}"} -o "$tmp/releases.json" \
  "https://api.github.com/repos/$REPO/releases?per_page=100" ||
  fail "could not list the releases of $REPO (GitHub may be limiting this address: try again in a few minutes)"
ok "found the newest builds"

# One tool at a time, so each has its own progress bar and a failure names the tool it belongs to.
for t in "${tools[@]}"; do
  "download_$t"
  "install_$t"
done

# Official installers put their own directory in front of PATH from ~/.bashrc (opencode: ~/.opencode/bin, Bun:
# ~/.bun/bin, npm: its global bin), so an earlier opencode/cline/bun would still win over these. Re-append one line
# at the very end of each shell rc file on every run: the last line to prepend wins.
marker='# legacy-cpu-agents: keep the old-CPU builds first on PATH'
echo
say "Making new terminals find these builds first"
for rc in "$HOME/.bashrc" "$HOME/.zshrc"; do
  [ -f "$rc" ] || [ "$rc" = "$HOME/.bashrc" ] || continue
  touch "$rc"
  # Drop our previous marker line and the export after it, then append them again.
  awk -v m="$marker" '$0 == m { skip = 1; next } skip { skip = 0; next } { print }' "$rc" >"$tmp/rc" && cat "$tmp/rc" >"$rc"
  printf '%s\nexport PATH="%s:$PATH"\n' "$marker" "$BIN" >>"$rc"
  ok "$(short "$rc") puts $(short "$BIN") first on PATH"
done
# fish (the default shell of some desktops, e.g. illogical-impulse on Arch) doesn't read ~/.bashrc: same idea in
# its config.fish, with fish's own command for putting a directory first.
fish_rc=${XDG_CONFIG_HOME:-$HOME/.config}/fish/config.fish
if command -v fish >/dev/null || [ -f "$fish_rc" ]; then
  mkdir -p "$(dirname "$fish_rc")"
  touch "$fish_rc"
  awk -v m="$marker" '$0 == m { skip = 1; next } skip { skip = 0; next } { print }' "$fish_rc" >"$tmp/rc" && cat "$tmp/rc" >"$fish_rc"
  printf '%s\nfish_add_path --move --prepend "%s"\n' "$marker" "$BIN" >>"$fish_rc"
  ok "$(short "$fish_rc") puts $(short "$BIN") first on PATH"
fi

# Every other copy of the installed tools that PATH can reach, and how to remove it.
removal_hint() { # <tool> <path>
  local real; real=$(readlink -f "$2" 2>/dev/null || echo "$2")
  case "$real" in
    */node_modules/*) case "$1" in opencode) echo "npm uninstall -g opencode-ai" ;; *) echo "npm uninstall -g $1" ;; esac ;;
    "$HOME/.opencode/"*) echo "rm -rf ~/.opencode   (and delete the ~/.opencode/bin PATH line in ~/.bashrc)" ;;
    "$HOME/.bun/bin/"*) [ "$1" = bun ] && echo "rm ~/.bun/bin/bun ~/.bun/bin/bunx" || echo "bun remove -g ${1/opencode/opencode-ai}" ;;
    "$HOME"/*) echo "rm '$2'" ;;
    *) echo "sudo rm '$2'" ;;
  esac
}
found=0
for t in "${tools[@]}"; do
  [ "$t" = agy ] && continue
  while IFS= read -r p; do
    [ -n "$p" ] && [ "$p" != "$BIN/$t" ] || continue
    [ $found = 1 ] || warn "older copies are still installed (they crash on this CPU). New terminals use the old-CPU builds anyway, but you can remove them:"
    found=1
    printf '    %-34s remove with: %s\n' "$p" "$(removal_hint "$t" "$p")" >&2
  done < <(type -ap "$t" 2>/dev/null | awk '!seen[$0]++')
done

took=$((SECONDS - start))
echo
say "${G}Done$N in $((took / 60))m $((took % 60))s. Installed in $(short "$BIN"):"
for line in "${installed[@]}"; do ok "$line"; done
echo
say "Next: open a ${B}NEW$N terminal, then run one of: ${tools[*]}"
info "(to keep using this terminal instead:  hash -r; export PATH=\"$BIN:\$PATH\")"
info "Check which copy runs with:  which -a ${tools[*]}"
