# Elsewhere

A browser on one computer, viewed and driven from another. The browser engine runs on the
server (the Mac mini), under `elsewhered`: Context.dev's Blood Browser by default (experimental),
or Chromium when chosen with `--engine chromium`. The client (`elsewhere`) receives JPEG frames and sends
mouse and keyboard input back. Both are written in [Blood](https://github.com/anomalyco/blood).

Status: the PRD's browser features are in: tabs, reconnect, search, loading and stop, honest
errors, tab and idle limits, explicit downloads, a destination policy and an engine adapter. Phase 0 (the feasibility spike) results are kept below.

## Quick start

Two machines: the **server** runs the browser engine (for example a Mac mini at home), the
**client** shows it (your MacBook). They talk over SSH, so the client needs key-based SSH access to
the server, for example over Tailscale. Both need Blood 0.0.19 and Clang 20+ to build (see
[Build](#build); on macOS the Xcode clang works).

### 1. Install on the server

With the installer (it clones into `~/.local/src/elsewhere`, builds, and installs the service):

```sh
curl -fsSL https://raw.githubusercontent.com/cesarferreira/elsewhere/main/scripts/install.sh | sh -s -- server --chrome PATH
```

Or by hand:

```sh
git clone https://github.com/cesarferreira/elsewhere && cd elsewhere
make daemon                                   # builds bin/elsewhered
```

Get an engine. Chromium is the tested one: download `chrome-headless-shell` for your platform from
[Chrome for Testing](https://googlechromelabs.github.io/chrome-for-testing/) and unzip it.
Blood Browser (`blood-browser`) also works, as an experimental engine for controlled test pages.

Install the daemon as a login service, naming the engine:

```sh
make install-daemon ARGS="--chrome $HOME/chrome-headless-shell-mac-arm64/chrome-headless-shell"
# or: make install-daemon ARGS="--blood-browser $HOME/bin/blood-browser"
```

This copies `elsewhered` to `~/.local/bin`, starts it now and at every login, and restarts it if
it exits. It listens on 127.0.0.1:7330 only. Then:

- turn on **Remote Login** for your account (System Settings → General → Sharing → Remote Login),
  and allow only your own keys and devices (SSH keys, tailnet ACLs);
- check the setup: `~/.local/bin/elsewhered doctor`, then `~/.local/bin/elsewhered status`.

To try it without installing a service, `bin/elsewhered start --engine chromium --chrome PATH`
runs it in the background (`bin/elsewhered stop` stops it), or `bin/elsewhered run ...` in the
foreground.

### 2. Connect from the client

With the installer (builds `~/.local/bin/elsewhere`; on macOS also `~/Applications/Elsewhere.app`):

```sh
curl -fsSL https://raw.githubusercontent.com/cesarferreira/elsewhere/main/scripts/install.sh | sh -s -- client --host mini
```

Or by hand:

```sh
ssh mini true                                 # once: accept the host key and check that keys work
git clone https://github.com/cesarferreira/elsewhere && cd elsewhere
make client                                   # builds bin/elsewhere
bin/elsewhere connect ssh:mini
```

The installer builds from source, so Blood 0.0.19 and Clang 20+ must already be installed. While
the repository is private, `raw.githubusercontent.com` needs credentials: fetch the script with
`gh api repos/cesarferreira/elsewhere/contents/scripts/install.sh -H "Accept: application/vnd.github.raw" | sh -s -- client --host mini`
instead (git then clones with your GitHub credentials).

`mini` is whatever `ssh` reaches without a password prompt: an alias in `~/.ssh/config`, a
MagicDNS name or a Tailscale IP. On first connect the client fetches the daemon's token over SSH
(`~/.elsewhere/token`, mode 0600), opens a tunnel to the daemon's loopback port, and shows the
browser window. It reconnects by itself if the link drops.

On macOS, make it an app you can open from the Dock:

```sh
make app ARGS="--addr ssh:mini"               # writes dist/Elsewhere.app and ~/.elsewhere/address
cp -R dist/Elsewhere.app /Applications/
```

### 3. If something is wrong

- On the server: `elsewhered doctor` (setup), `elsewhered status`, `elsewhered logs -f`.
- "elsewhered refused the connection: bad token": after `elsewhered token rotate`, clients using
  `ssh:HOST` fetch the new token on their own; otherwise copy `~/.elsewhere/token` again.
- "cannot reach elsewhered": check `ssh mini true` works without a prompt and the daemon is running.
- Page addresses on your local network are blocked by design (see [Destination policy](#destination-policy)).

## Layout

| Path | What |
|---|---|
| `proto/` | Wire protocol v1 shared by both sides: typed client and daemon messages, framing, handshake |
| `elsewhered/` | Daemon: launches Chromium, speaks CDP over WebSocket, keeps the tabs, screencasts the shown one to one authenticated client, translates input, adapts JPEG quality |
| `elsewhere/` | Client: `connect` (native window via `pkg/ui`) and `probe` (headless measurement harness) |
| `scripts/build.sh` | Builds both binaries into `bin/` and runs the unit tests |

```
elsewhere (client)  --TCP: HELLO, MOUSE, KEY, NAV, VIEWPORT, TAB_*...-->  elsewhered  --CDP/WebSocket-->  Chromium (headless)
                    <--WELCOME, FRAME, URL, TITLE, TABS, DOWNLOAD, FILE, CLIPBOARD, STATS, BYE--     <--screencastFrame--
```

Every message is `u32 length | u8 kind | body`, with little-endian fields and length-prefixed
UTF-8 strings (`proto/lib.blood`). The client's first message must be HELLO with the protocol
version and the token. The daemon answers WELCOME, or REJECT and closes. Unknown kinds are
skipped, so either side can add messages.

The daemon is one thread with one poll loop over the listener, the DevTools socket, signals and
every client socket. Client sockets are non-blocking with a send queue. A screencast frame is
acked to Chromium only once the queue has handed it to the kernel, so a slow link slows Chromium
down instead of piling up frames, and input is still read while a frame is on the wire.

Each tab is a Chromium page target with its own CDP session on the one DevTools socket; only the
shown tab is screencast. Tabs the client opens (TAB_NEW) and popups (`target=_blank`,
`window.open`) both arrive as `Target.targetCreated`, are attached, and are shown, as a browser
does. Closing the shown tab shows its right-hand neighbour (else the left); closing the last tab,
from the client or by `window.close()`, opens the start page. TABS lists every tab after each
change.

Downloads are off unless the daemon runs with `--allow-downloads` (Chromium is told to deny
them, and the client sees an error). When on, Chromium saves each file into the daemon's download
directory under a GUID (`Browser.setDownloadBehavior`), and the finished file is renamed to its
real name and **stays on the server**. The client hears DOWNLOAD progress and then a `Ready`
state; nothing reaches the client machine until you press Shift+Cmd+S (EXPORT). The daemon then
streams the file in 256 KiB FILE chunks, never queueing more than 2 MiB ahead so frames keep
flowing. The client writes `~/Downloads/<name>.part` and renames it when the last chunk arrives,
numbering the name (`report (1).pdf`) if it is taken. Both sides reduce the page's suggested
name to a plain file name (no directories, hidden names or control characters). A client that
reconnects mid-transfer hears the download as `Ready` again and can re-export it.

Chromium outlives client connections, so a reconnecting client finds the page as it left it. The
newest authenticated client wins, so a laptop that lost its network can reconnect at once; the
client it replaces gets BYE and exits instead of fighting back.

The client reconnects on its own when the connection drops or the daemon restarts. It keeps the
window and the last frame on screen under a "Disconnected" panel, retries after 0.5 s, doubling up
to 5 s (Cmd+R retries at once), and sends its viewport again once it is back. While disconnected,
page input is dropped, not queued: nothing typed or clicked then reaches a page later, and nothing
falls back to a local browser. A REJECT (bad token, wrong version) or a BYE ends the client
with exit status 1, since retrying would not help. The
profile directory (default `~/.elsewhere/profile`) keeps cookies and logins between daemon runs.

The open tabs (URL, title, which one is shown) are saved to a SQLite file (`--db`, default
`~/.elsewhere/elsewhere.db`) at most once a second after a change, and at shutdown. The next
start reopens them in order and shows the same tab. The file is written by `pkg/bsqlite` and is a
normal SQLite 3 database, readable with `sqlite3`. Titles of background tabs are refreshed by
polling one tab a second, since headless Chromium does not report them. The same file keeps
history (each http(s) page shown, with its title) and bookmarks, which feed the omnibar's
suggestions (SUGGEST / SUGGESTIONS) and the bookmark star (BOOKMARK / BOOKMARKED).

At most `--max-tabs` tabs (default 5) are open at once: a new tab past that is refused with
`tab limit reached`, and a popup past it is closed with a notice. After `--idle-timeout` minutes
(default 120) with no client connected, the daemon frees the live pages (their JavaScript state and
memory go) but keeps their addresses, saved like any tab list; the next client that connects gets
them reopened. Pages keep running for as long as a client stays connected or until that timeout.

## Build

You need Blood 0.0.19 and Clang 20 or newer. Clang 17 fails: Blood's IR uses intrinsics without
declaring them.

```sh
export BLOOD_CC=/path/to/clang-20   # on macOS, build.sh defaults to the Xcode clang
scripts/build.sh                    # both binaries + the unit tests
scripts/build.sh daemon             # only bin/elsewhered (all the Mac mini needs)
scripts/build.sh client             # only bin/elsewhere
```

Or through `make` (`make help` lists the targets): `make all`, `make daemon`, `make client`,
`make test`, `make check`, `make lint`, `make app ARGS="--addr ssh:mini"`,
`make install-daemon ARGS="--blood-browser PATH"`, `make uninstall-daemon`, `make clean`.

On Linux the window client also needs desktop headers and wgpu-native v29, plus one compiler
workaround (see Toolchain notes):

```sh
sudo apt install libxkbcommon-dev libwayland-dev libxcb-randr0-dev libfontconfig-dev \
                 libfreetype-dev libharfbuzz-dev libvulkan-dev mesa-vulkan-drivers
# wgpu-native v29.0.1.1 (github.com/gfx-rs/wgpu-native): headers into /usr/local/include/webgpu,
# libwgpu_native.so into /usr/local/lib, then `sudo ldconfig`.
```

## Install

On the Mac mini, after `scripts/build.sh daemon`:

```sh
scripts/install-daemon.sh --blood-browser ~/bin/blood-browser          # experimental engine
scripts/install-daemon.sh --chrome ~/chrome/chrome-headless-shell-mac-arm64/chrome-headless-shell
```

This copies `elsewhered` to `~/.local/bin` and installs a launchd agent
(`~/Library/LaunchAgents/dev.elsewhere.elsewhered.plist`) that starts it at login and restarts it
if it exits, listening on 127.0.0.1:7330 only (`--port` changes the port). Turn on Remote Login
(System Settings → General → Sharing) for the account, and limit who can reach it with your
tailnet ACLs and SSH keys. Logs go to `~/.elsewhere/elsewhered.log`. On Linux the same script
installs a systemd user unit instead. `--print` shows the service file without installing;
`--uninstall` removes it (keeping `~/.elsewhere`).

On the MacBook, after `scripts/build.sh client`:

```sh
ssh mini true                               # once, from a terminal: accept the host key, check keys
scripts/make-app.sh --addr ssh:mini         # writes dist/Elsewhere.app and ~/.elsewhere/address
cp -R dist/Elsewhere.app /Applications/
```

`mini` is any host your `ssh` reaches without a prompt: an alias in `~/.ssh/config`, a MagicDNS
name or a Tailscale IP. The client runs `ssh -N -L 127.0.0.1:<free port>:127.0.0.1:7330 mini`
(BatchMode, ExitOnForwardFailure, keep-alives), connects through it, and opens a new tunnel when
the old one dies. On first connect it fetches the daemon's token with `ssh mini cat
~/.elsewhere/token` and saves it to `~/.elsewhere/token` (mode 0600). The app runs `elsewhere
connect` with no address, which reads `~/.elsewhere/address`.

## Run

On the server:

```sh
bin/elsewhered --blood-browser ~/bin/blood-browser      # experimental, test pages only
bin/elsewhered --engine chromium --chrome ~/chrome/chrome-headless-shell-mac-arm64/chrome-headless-shell
```

The engine is chosen by name and never switched or substituted: `--chrome` without
`--engine chromium` is an error. What each engine supports, how the daemon probes it at startup,
and what is still unverified for Blood Browser is in
[docs/engine-capabilities.md](docs/engine-capabilities.md). The client's status line names the
engine (`blood (experimental)`), and its limits appear as a notice on connect.

It listens on 127.0.0.1:7330 and refuses a non-loopback `--listen` unless also given
`--allow-remote-listen`. On first run it writes a random token to `~/.elsewhere/token` (mode
0600); the client fetches it over SSH, or you can copy it, or set `$ELSEWHERE_TOKEN` on the client.

Commands (`elsewhered help` lists them; with none, or with only flags, it runs in the foreground,
which is how the installed service starts it):

| Command | What |
|---|---|
| `elsewhered run [FLAGS]` | Run in the foreground |
| `elsewhered start [FLAGS]` | Run in the background (detached, own session), output appended to `~/.elsewhere/elsewhered.log`; returns once it accepts connections |
| `elsewhered stop` | SIGTERM the running daemon and wait for it (it shuts its engine down) |
| `elsewhered status` | Running or not (exit 0 / 3), listen address, engine binary, config, log, installed service |
| `elsewhered doctor` | Check the setup without changing anything: listen address, engine binary, token and profile permissions, state database, port conflicts; exit 1 on a failure |
| `elsewhered token rotate` | Write a new token (mode 0600). New connections need it at once; clients using `ssh:HOST` fetch it on their next connection |
| `elsewhered logs [-n N] [-f]` | The end of the log; `-f` follows it |

The running daemon's pid is in `~/.elsewhere/elsewhered.pid` (`--pid-file`); a second `run` refuses
to start while it is alive. When the engine exits under it, the daemon starts it again after 1 s
(doubling up to 30 s), reopens the saved tabs and tells the next client why; after 5 exits in 10
minutes it gives up and exits (the service manager may then restart the whole daemon).

Settings can live in a config file, `~/.elsewhere/config.json` or `--config PATH`: one JSON object
whose keys are the flag names without dashes. Switches take `true`/`false`, `engine-arg` a list.
Flags given on the command line override it; an unknown key or wrong type is refused.

```json
{
  "engine": "chromium",
  "chrome": "/Applications/chrome-headless-shell/chrome-headless-shell",
  "max-tabs": 5,
  "idle-timeout": 120,
  "allow-downloads": false
}
```

Daemon flags:

| Flag | Default | What |
|---|---|---|
| `--listen HOST:PORT` | `127.0.0.1:7330` | Address to accept clients on (loopback only) |
| `--allow-remote-listen` | off | Permit a non-loopback `--listen` |
| `--engine blood\|chromium` | `blood` | Which engine renders pages |
| `--blood-browser PATH` | `blood-browser` on `PATH` | Blood Browser binary |
| `--engine-port N` | `9222` | Loopback port of Blood Browser's CDP server |
| `--engine-arg ARG` | none | Extra argument for `blood-browser serve --cdp` (repeatable) |
| `--frames screencast\|screenshot` | per engine | How frames are captured (Blood: screenshot until screencast is verified) |
| `--chrome PATH` | `chrome-headless-shell` on `PATH` | Chromium binary (needs `--engine chromium`) |
| `--profile DIR` | `~/.elsewhere/profile` | Chromium profile (cookies, logins) |
| `--token-file PATH` | `~/.elsewhere/token` | Shared secret; created when missing |
| `--db PATH` | `~/.elsewhere/elsewhere.db` | State database: open tabs, history, bookmarks |
| `--allow-downloads` | off | Let pages download files; they stay on the server until the client exports one |
| `--downloads DIR` | `~/.elsewhere/downloads` | Where downloaded files are kept |
| `--fresh` | off | Ignore the saved tabs and start with one tab at `--url` |
| `--allow-private` | off | Let pages reach loopback, private, link-local and tailnet addresses (local test pages only) |
| `--size WxH` | `1280x800` | Viewport until a client sends its own |
| `--quality 1-100` | `70` | Starting and highest JPEG quality |
| `--no-adapt` | off | Hold JPEG quality fixed (for measurements) |
| `--device-scale 1\|2` | 2 on macOS, 1 elsewhere | Pixel density Chromium renders at |
| `--url URL` | `about:blank` | Start page: the first tab when none are saved, and new tabs |
| `--search URL` | `https://duckduckgo.com/?q=%s` | Search page for omnibar search terms; `%s` becomes the encoded terms |
| `--max-tabs N` | `5` | Most tabs open at once (1–50) |
| `--idle-timeout MIN` | `120` | Free live pages after this long with no client, reopening them on connect (0 = never) |
| `--no-sandbox` | off | Containers only; never on the Mac |
| `--config PATH` | `~/.elsewhere/config.json` if present | Read settings from this JSON file first |
| `--log PATH` | `~/.elsewhere/elsewhered.log` | Where `start` writes output and `logs` reads |
| `--pid-file PATH` | `~/.elsewhere/elsewhered.pid` | The running daemon's pid, for `stop` and `status` |

SIGTERM or Ctrl-C shuts Chromium down with the daemon. `ELSEWHERED_TRACE_CDP=1` logs every CDP
command sent (with URLs: for debugging only).

On the client:

```sh
bin/elsewhere connect ssh:mini [--token-file PATH] [--downloads DIR]
bin/elsewhere connect 127.0.0.1:7330          # same machine, no tunnel
bin/elsewhere probe --addr 127.0.0.1:7330 [--out DIR] [--clicks N] [--scroll-secs N] https://example.com ...
```

`--downloads DIR` saves downloads somewhere other than `~/Downloads`. Without an address, `connect` uses `$ELSEWHERE_ADDR`, else the first line of
`~/.elsewhere/address`. `$ELSEWHERE_SSH` replaces the `ssh` program (a wrapper adding options). `ELSEWHERE_TRACE_EVENTS=1` logs the window's raw
host events.

Window shortcuts (Cmd on macOS, Ctrl on Linux):

| Keys | Action |
|---|---|
| L | Edit the address (Enter goes, Escape cancels) |
| [ / ] / R | Back / forward / reload (while disconnected, R reconnects now) |
| . | Stop loading |
| C | Copy the page's selection to this machine's clipboard |
| V | Paste this machine's clipboard into the page |
| X | Copy the selection here, then cut it in the page |
| Shift+S | Save the newest download to this machine (it stays on the server too) |
| D | Bookmark the page, or remove its bookmark (the ☆/★ before the address; clicking it does the same) |
| T | New tab, with the address ready to type |
| W | Close the tab |
| 1–8 / 9 | Show that tab / the last tab |
| Ctrl+Tab / Ctrl+Shift+Tab | Next / previous tab |

The address bar takes an address or search terms. Text with a scheme (`https://`, `about:`), or
whose host part is `localhost`, an IP address, has a port, or has a dot between labels
(`example.com`, `node.js`) opens as an address; anything else, including text with spaces, is
searched for on the daemon's `--search` page. A leading `?` always searches. The client decides
which and sends only the action (NAV Go or NAV Search); the daemon builds the search address and
checks it against the destination policy like any other.

While the address is being edited, matching bookmarks (★) and history appear under it; Up/Down
pick one, Enter or a click opens it. An empty address lists bookmarks and recent pages.

Clicking a tab shows it, its × closes it, + opens a new one, and clicking the address bar edits it.
The button after the star reloads (↻), or stops (✕) while the page loads; a loading tab shows ◌
before its name. The status line is drawn by the client, never by the page: `connected · host ·
engine · round trip · title`, the round trip measured by PING every 2 s. A navigation that fails
says why (`could not open the page: net::ERR_NAME_NOT_RESOLVED`), with the address that failed
kept in the bar rather than the engine's internal error page.

Every other key and chord goes to the page. Cmd is sent as the platform's shortcut key: Meta when
Chromium runs on macOS, Ctrl elsewhere. On macOS the daemon also sends the editing command
(select all, undo, word and line movement) that headless Chromium would otherwise take from the
missing menu bar.

### Security

The daemon listens on loopback only; the network path is OpenSSH (over Tailscale), so
authentication and encryption are OpenSSH's, and Elsewhere does no cryptography of its own. The
token is a second, app-level check that keeps other local users out. Tokens are compared in
constant time, connections that don't complete the handshake within 5 s are dropped, and oversized
or malformed messages close the connection.

### Privacy: what the client machine knows

Pages are fetched by the server. The client machine's network sees only the SSH connection to
the server: no DNS lookups, no connections to sites, no cookies. The client receives screen frames
and the current tab's URL and title (for the address bar and tab strip), and keeps them in memory
only. It writes no history, cache or cookies: history, bookmarks and open tabs live in the
server's database, and the client's log holds connection errors only. Neither side logs URLs or
titles; the daemon logs tab and download numbers instead.

Limits:
- Whatever is on screen can be seen by anything that can see the screen or the client process:
  screen recording, an MDM agent or device administrator, accessibility tools, swap or a memory
  dump. Hiding activity from the machine's administrator is not a goal.
- Clipboard copies, and downloads you explicitly save (Shift+Cmd+S), land on the client.

### Destination policy

The browser runs on the server, so a page could otherwise reach the server's own services, its
LAN, the tailnet, or a cloud metadata endpoint. Every request, including redirects, subresources
and `fetch()`, is paused by CDP `Fetch` interception and checked; typed URLs are checked before
navigating. Refused:

- schemes other than http(s) and ws(s) (`file:`, `chrome:`, `javascript:`, `ftp:`); `about:blank`,
  `data:` and `blob:` are allowed
- `localhost`, 127.0.0.0/8, `::1`, 0.0.0.0
- 10/8, 172.16/12, 192.168/16, fc00::/7, IPv4-mapped forms of these
- 169.254/16 (link-local and cloud metadata), fe80::/10
- 100.64/10 and fd7a:115c:a1e0::/48 (Tailscale), `*.ts.net`
- `*.local`, `*.internal`, `*.lan`, `*.home.arpa`, and single-label names like `router`

A blocked page shows `blocked: …` in the status bar. `--allow-private` turns the address checks
off, for local test fixtures. Hostnames are judged by name, not by the address they resolve to,
so a public name that resolves to a private address (DNS rebinding) gets through. On a server
that matters, also firewall private ranges for the daemon's user.

## Phase 1 results

Same machine and setup as Phase 0 below (Linux VM, loopback, Chrome for Testing 159 headless
shell, 1280x800, quality 70, 1x render).

| Measure | Phase 1 | Phase 0 |
|---|---|---|
| Round trip through the daemon (ping) | p50 0.2 ms | p50 0.6 ms (daemon polled CDP for 0.5 ms each turn) |
| Click to changed frame | p50 13.0 ms, p95 14.1 ms; 40/40 colour checks | p50 13.3 ms, p95 14.7 ms |
| Keystroke to frame | p50 14.6 ms, p95 17.6 ms | p50 14.8 ms |
| Sustained scroll | 59 fps, 76 Mbit/s | 59 fps, 76 Mbit/s |
| Idle daemon CPU | about 0% (blocked in poll) | a 0.5 ms wait loop |

**Adaptive quality, through a 10 Mbit/s userspace throttling proxy** (15 s of continuous
scrolling): the send queue was busy 80–100% of each second, so quality stepped 70 → 55 → 40 → 25.
Frames shrank from 155 KiB to 94 KiB on average and the frame rate rose from 7 fps (fixed quality)
to 12 fps, ramp-up included. Clicks still answered in 18.7 ms p50. After three calm seconds
quality climbs back 5 points at a time. Unthrottled loopback never lowered it.

**Retina.** With `--device-scale 2`, a client asking for scale 2 got 2400x1400 frames for a
1200x700 viewport, and a scale-1 client got 1200x700 from the same render. Rendering at 2x costs
this GPU-less VM half its throughput (click 28 ms, scroll 30 fps), so 2x is the default only on
macOS, where Chromium renders on the GPU. Not yet measured on a Mac.

**Window input (X11 on Xvfb, driven by `xdotool`, checked through a test page that reports its
own state):**

| Check | Result |
|---|---|
| Typing `Hi you` | Field shows it; the page saw keydown for every key (`H,i, ,y,o,u`) |
| Ctrl+A, then typing | Selected all, then replaced it |
| Double-click a word | Selected `charlie`; page counted one dblclick |
| Ctrl+C | `charlie` on the client's X clipboard |
| Ctrl+V with `PASTED` on the client clipboard | Inserted at the caret |
| Drag across text | Selected `alpha bravo` |
| Ctrl+X | Selection on the client clipboard |
| Arrow keys, Backspace, End, non-ASCII text | Arrive as key events |
| Resize the window to 1000x700 | Page viewport became 1000x664 (window minus toolbar) |
| Wrong token / no token / HTTP request to the port | Refused with a reason / clear error / dropped |
| Second client connects | First gets BYE (`another client took over`), exits 1; page state kept |
| Click a `target=_blank` link | Popup opens as a second tab and is shown |
| Click a tab, Ctrl+2, Ctrl+Tab, Ctrl+Shift+Tab | The right tab shown each time (checked by page colour) |
| Ctrl+T, type a URL, Enter | Third tab opens and loads it |
| Ctrl+W, a tab's ×, `window.close()` in the last tab | Tab closes, neighbour shown; last close reopens the start page |
| Click a link to a 3 MB file, then one with `download="../../evil.html"` | Both saved in the client's downloads folder; SHA-256 matches; second named `_.._evil.html` (before export became explicit) |
| Same 3 MB link without `--allow-downloads` | Refused: nothing written on either side, `downloads are off` shown |
| With `--allow-downloads`: click it, then Shift+Ctrl+S | File kept on the server as `big file.bin`, client folder empty until the shortcut; then saved, SHA-256 matches |
| Links, a redirect, an `<img>` and a `fetch()` to loopback and 169.254.169.254 from a public-named page | All blocked by Fetch interception; `blocked: …` shown for navigations |
| Three tabs, second shown, daemon stopped and started | Same three tabs in order, second shown; `sqlite3` reads the file, integrity `ok` |
| `connect ssh:mini` with no local token (test sshd on :2222) | Token fetched over ssh, saved 0600; connected through `-L 127.0.0.1:<port>:127.0.0.1:7330` |
| ssh tunnel killed under a running client | Reconnected within 1 s through a new tunnel |
| `--listen 0.0.0.0:7330` | Refused without `--allow-remote-listen` |
| Daemon killed and restarted under a running client | Client retries (0.5 s → 5 s), reconnects, resends viewport |
| SIGTERM | Daemon exits, no Chromium processes left |
| Type `hello world` in the address bar | Daemon's `--search` page opened with `q=hello%20world` |
| Open a page that takes 6 s, click ✕ after 2 s | ◌ on the tab and ✕ in the toolbar while loading; stop leaves the previous page |
| Type `nothing-here.invalid` | `could not open the page: net::ERR_NAME_NOT_RESOLVED`; the bar shows that address |
| `--max-tabs 2`: open a second tab, then a third | Second opens; third refused with `tab limit reached (2)` |
| Daemon stopped under a running client | Last frame veiled with `Disconnected from …`; reconnects when it is back |
| `--idle-timeout 1`, client closed for 70 s, then reconnected | `freeing 2 tabs`; on connect both reopened and the shown one shown |

## Phase 0 results

The original spike, kept for reference. Measured on a Linux x86-64 VM (8 cores), with daemon, Chromium and client all on one host
(loopback), Chrome for Testing 159 headless shell, 1280x800, JPEG quality 70.

| Measure | Result |
|---|---|
| Round trip through the daemon (ping) | p50 0.6 ms, p95 0.7 ms |
| Click to changed frame, end to end | p50 13.3 ms, p95 14.7 ms; 40/40 frames showed the expected colour (decoded and checked) |
| ...of which inside Chromium (input dispatched to frame) | p50 12.9 ms, p95 14.2 ms |
| Keystroke to frame | p50 14.8 ms, p95 15.6 ms |
| Sustained scroll | 59 fps, 76 Mbit/s, 156 KiB per frame |
| Real sites (example.com, Wikipedia, Hacker News, GitHub, BBC News) | All rendered correctly (frames inspected) |

JPEG quality against scroll bandwidth (still 59 fps; click latency barely changes):

| Quality | Mbit/s | KiB per frame |
|---|---|---|
| 30 | 45 | 91 |
| 50 | 59 | 120 |
| 70 | 76 | 156 |
| 90 | 123 | 251 |

Text stays readable at quality 30.

### What this says

1. **Latency is fine.** Chromium's own render-and-encode time (about 13 ms) accounts for nearly
   all of it. Over Tailscale, add the network round trip. LAN or Wi-Fi should stay under one 60 Hz
   frame plus RTT.
2. **Bandwidth is the real problem.** CDP screencast sends a full JPEG for every changed frame.
   Scrolling at 60 fps needs 45–120 Mbit/s. That's fine on a home LAN, too much away from home.
   Phase 1 should cap fps when bandwidth is short, send only damaged regions, or move to a video
   codec (H.264/VP9).
3. **Blood held up.** WebSocket (`pkg/http`), process spawning, sockets, base64, JSON and JPEG
   decoding (`pkg/image`) all worked without workarounds in the Blood code itself.
4. **The Blood native UI works on Linux.** See "Native window" below. macOS is still untested, and
   so are IME composition, trackpad momentum scrolling and focus handling, none of which Xvfb can
   produce.

### Native window (Linux, X11 on Xvfb, lavapipe CPU Vulkan)

`elsewhere connect` opened a real X11 window. Driven with `xdotool` and checked by screenshot:

| Check | Result |
|---|---|
| Live frames, toolbar, URL and fps readout | Works; Wikipedia renders at full resolution |
| Address bar (Ctrl+L, type, Enter) | Works |
| Clicking a page button 3 times | Page counted 3 |
| Typing `hello wörld`, then Backspace, Enter | Field shows `hello wörl`; Backspace and Enter arrive as key events |
| Mouse wheel | Page scrolled (`scrollY` 144) |
| Client time per frame | JPEG decode 1.5–2.2 ms (Blood `pkg/image`), upload 0.4 ms, draw 6–7 ms (CPU Vulkan; a GPU will be faster) |
| Client frame rate on an animating page | 58 fps after a one-second warm-up (the first second is about 15–20 fps) |

The test found and fixed three bugs: frames decoded at 1/8 size (`jpeg_decode` scale is in eighths),
Space was dropped (hosts send it as a named key, not text), and Ctrl+L appended to the old URL
instead of replacing it.

### Limits of these numbers

- Loopback only. No real network latency, loss or Wi-Fi jitter.
- "Click to changed frame" is measured to the first frame after input. On a page that animates on
  its own, that frame might not be the response. The click test uses a static page and checks the
  pixel, so it is exact; the typing test is not checked by pixel.
- In the site table, "first frame" can be a repaint of the previous page. Pages that keep
  animating (Wikipedia, GitHub) never go quiet, so "settled" hits the 20 s cap.
- One VM, one run. Nothing was measured on a Mac.

## Known gaps

- **No audio.** Screencast has no sound.
- **Bandwidth.** Adaptive quality helps, but CDP screencast still sends a full JPEG per changed
  frame. Scrolling needs roughly 10–20 Mbit/s even at quality 25. Damage regions or a video codec
  remain the real fix.
- **Kernel buffering.** The send queue only sees backpressure once the kernel's socket buffers are
  full, so quality reacts a second or two late and a burst of frames can queue behind input on a
  slow link. TCP_NODELAY is not set either (Blood's std has no `setsockopt`); small input messages
  could wait on Nagle over a real network.
- **Not tested on macOS.** Retina, the macOS editing commands, trackpad momentum and IME
  composition are written but unverified; Xvfb can't produce them. Typing uses a US key layout
  for DOM `code`s.
- **Linux hosts send printable keys as text only**, so the client synthesizes keydown/keyup for
  them; key repeat therefore shows as repeated presses.
- **Titles are polled** once a second, because headless Chromium does not report script title
  changes.
- **Connect is blocking.** Reaching a host that drops packets (rather than refusing) blocks the
  window until the OS connect timeout.
- **Tab history is not saved.** A restored tab reloads its URL; its back/forward list starts empty.

## Toolchain notes (Blood 0.0.19 on Linux)

- **Clang:** needs 20 or newer, as above.
- **Native tests don't link:** `blood test` with the native engine fails with a thread-local
  symbol mismatch against the precompiled std archive (`__blood_arena_base`). `--engine vm` works,
  and `blood build` works.
- **Header sandbox:** C dependencies (`pkg/ui`) refuse headers outside system paths, including a
  clang resource directory under `$HOME`.
- **Linux window host:** `pkg/ui` needs the desktop headers and wgpu-native listed under Build.
  Without them `elsewhere connect` exits with "native window host unavailable", even for an
  offscreen (Headless) surface.
- **Inline-asm clash:** Blood compiles all C with `-fno-gnu-inline-asm`, but once the desktop headers
  exist, `pkg/ui`'s Linux host records its link libraries with inline asm (`UI_LINUX_DEP_LIB`), so
  the build fails. Local workaround: a `BLOOD_CC` wrapper that drops that one flag for `pkg/ui`'s
  `linux/*.c` only (`~/.local/llvm20/clang-blood-ui` on the test machine). This is a Blood 0.0.19
  bug to report upstream, not something to ship.
- **Chromium sandbox:** in containers, Chromium's sandbox needs user namespaces. `--no-sandbox` is
  opt-in for that case only; never use it on the Mac.
