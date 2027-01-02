<div align="center">
  <h1>offsite</h1>
  <p>
    A remote browser for machines you own: the server runs Chromium or Blood Browser and does all the networking, a native client shows its pixels and sends back your input
  </p>

  <p>
    <img alt="Blood" src="https://img.shields.io/badge/Blood-0.0.30-8b0000">
    <img alt="macOS" src="https://img.shields.io/badge/macOS-arm64-000000?logo=apple">
    <img alt="Linux" src="https://img.shields.io/badge/Linux-x86--64-333333?logo=linux&logoColor=white">
    <img alt="Chromium" src="https://img.shields.io/badge/engine-Chromium%20%7C%20Blood%20Browser-4285F4?logo=googlechrome&logoColor=white">
    <img alt="SSH" src="https://img.shields.io/badge/transport-SSH%20%2F%20Tailscale-242424?logo=tailscale&logoColor=white">
    <img alt="License" src="https://img.shields.io/badge/license-MIT-green">
  </p>

  <img src="public/header.png" width="900" alt="offsite client showing cesarferreira.com via mac-mini, with the Inspect button and the blood engine label">
</div>

Offsite splits a browser across two computers you own:

- **The server** (say a Mac mini at home) runs the real browser. It owns all the network data:
  every DNS lookup and connection, the cookies and logins, history, bookmarks and downloads.
  Sites see its address.
- **The client**, the computer you sit at, never touches any of that. A native window shows
  pictures of the page and sends your mouse and keyboard back, over one encrypted connection to
  the server.

So the client's network, and anything watching it, sees a single encrypted stream to your server:
no sites, no DNS lookups, no cookies. What this hides and what it doesn't is under
[Privacy](#privacy). Both sides are written in [Blood](https://github.com/anomalyco/blood).

Engines: Chromium (what `offsite serve` sets up, tested) or Context.dev's
[Blood Browser](https://github.com/context-dot-dev/blood-browser) (experimental; `offsite serve
--engine blood` switches to it). The engine is never switched or substituted
silently.

## Install

You need [Tailscale](https://tailscale.com/download) on both computers, signed in to the same
account. Then:

**1. Install** (on both computers):

```sh
curl -fsSL https://raw.githubusercontent.com/cesarferreira/offsite/main/scripts/install.sh | sh
```

**2. Start the server** (on the computer that runs the browser, say a Mac mini):

```sh
offsite serve
```

**3. Open the window** (on the computer you sit at):

```sh
offsite client
```

That's it. `offsite serve` downloads Chromium (`chrome-headless-shell`, into `~/.offsite/chrome`)
the first time, then installs the server as a login service: it starts now, at every login, and
again if it exits. It listens on `127.0.0.1:7330` and on the machine's Tailscale address, never on a
plain LAN address (WireGuard encrypts the tailnet, and Offsite wraps its own connection in TLS).
`offsite client` finds the one device on your tailnet running the server, remembers it, and gets
its token by itself, since the device belongs to the same Tailscale account. On macOS the install
also puts **Offsite.app** in `~/Applications` (or updates the one in `/Applications`) to open from the Dock.

The install script downloads a prebuilt archive for macOS on Apple silicon. Elsewhere it builds
from source, which needs git, [Blood 0.0.30](https://github.com/anomalyco/blood) and Clang 20+ (see
[Requirements](#requirements)). Running it again updates, and restarts an installed server on the
new version. It installs into `~/.local/bin` (`PREFIX=/usr/local` changes that).

### More ways to run it

```sh
offsite client mac-mini                # a specific server, by its Tailscale machine or MagicDNS name
offsite serve --port 7400              # another port; run again later and the flags you set are kept
offsite serve --allow-downloads        # any daemon flag (see Options) goes into the service
offsite serve --engine blood           # switch to Context.dev's Blood Browser (experimental), downloaded if needed
offsite serve --engine chromium        # and back; every other setting is kept
offsite serve --chrome PATH            # your own chrome-headless-shell instead of the downloaded one
offsite serve --foreground             # run in this terminal instead of as a service
offsite serve --print                  # show the service file, change nothing
offsite serve --uninstall              # stop and remove the service (keeps ~/.offsite)
offsite doctor mac-mini                # client: checks Tailscale, the token, and that the server lets it in
offsite server doctor                  # server: checks the setup, changes nothing (also: status, logs -f)
```

A device of another Tailscale account pairs once:

```sh
offsite server pair               # on the server: prints a 6-digit code, valid 5 minutes, one try
offsite pair mac-mini 042917      # on the client
```

<details>
<summary>Without Tailscale: over SSH</summary>

Start the server with `offsite serve --no-tailscale` (it then listens on loopback only), turn on
**Remote Login** for your account (System Settings → General → Sharing → Remote Login) and allow
only your own keys. Then on the client:

```sh
ssh mini true                     # once: accept the host key, check that keys work
offsite client ssh:mini
```

`mini` is whatever `ssh` reaches without a password prompt. On first connect the client fetches
the token over SSH and opens a tunnel to the daemon's loopback port. A name Tailscale doesn't know
is tried this way too.

</details>

<details>
<summary>From a checkout</summary>

```sh
git clone https://github.com/cesarferreira/offsite && cd offsite
blood pkg fetch    # once per machine: Blood's package dependencies
make install       # both binaries into ~/.local/bin (PREFIX=/usr/local for elsewhere)
make app           # dist/Offsite.app (ARGS="--addr mac-mini" to name the server)
```

`make archive` builds the archive the install script downloads
(`dist/offsite-darwin-arm64.tar.gz`). `make release` publishes it as GitHub release `vVERSION`:
bump `version` in `offsite/package.blood` and `offsited/package.blood`, commit and push first (it refuses otherwise).

</details>

## Commands

`offsited help` lists them. With no command, or only flags, the daemon runs in the foreground
(this is how the installed service starts it). `offsite serve` is `offsited serve`. `offsite server COMMAND` runs the same commands
(`offsite server start --tailscale`, `offsite server pair`, ...), finding `offsited` next to
`offsite`, on `PATH` or in `~/.local/bin` (`$OFFSITED` overrides).

| Command | What |
|---|---|
| `offsited serve [FLAGS]` | Set this machine up as the server: download Chromium if no engine is named, install and (re)start the login service with the service's flags plus the ones given; `--foreground`, `--print`, `--uninstall` |
| `offsited run [FLAGS]` | Run in the foreground |
| `offsited start [FLAGS]` | Run in the background, output appended to `~/.offsite/offsited.log`; returns once it accepts connections |
| `offsited stop` | SIGTERM the running daemon and wait (it shuts its engine down) |
| `offsited status` | Running or not (exit 0 / 3), listen and Tailscale address, the running engine, config, log, installed service |
| `offsited doctor` | Check listen address, engine binary, token and profile permissions, state database, port conflicts; exit 1 on a failure |
| `offsited token rotate` | Write a new token (mode 0600); your own Tailscale devices and `ssh:HOST` clients get it on their next connection, paired ones pair again |
| `offsited pair` | Print a one-time code (5 minutes, one try) that lets a device of another Tailscale account in |
| `offsited logs [-n N] [-f]` | The end of the log; `-f` follows it |

With no flags, `status`, `doctor` and `pair` use the installed service's flags (shown as `config:`), so they check the daemon the service runs. Pass flags to check other settings instead.

The client:

```sh
offsite client [HOST] [--token-file PATH] [--downloads DIR] [--screenshot PNG] [--no-local-scroll]   # also `offsite [HOST]`, `offsite connect`
offsite serve [FLAGS]                        # offsited serve: this machine becomes the server
offsite pair HOST CODE
offsite doctor [HOST] [--token-file PATH]   # checks Tailscale, HOST, the token and offsited there
offsite server COMMAND [FLAGS]               # runs offsited on this machine
offsite probe --addr 127.0.0.1:7330 [--out DIR] [--clicks N] [--scroll-secs N] [--scale 1|2] https://example.com ...
```

| HOST | Goes to |
|---|---|
| `mac-mini` | That tailnet device, port 7330; a name Tailscale doesn't know is tried as `ssh:mac-mini` |
| `mac-mini:7400`, `100.88.7.6:7330` | Directly |
| `ssh:mini` | Through an SSH tunnel to the daemon's loopback port |
| (none) | `$OFFSITE_ADDR`, else `~/.offsite/address`, else the one tailnet device running offsited |

`offsite doctor` changes nothing. It reports where HOST goes, whether a token is needed, and asks
offsited whether this device would be let in, without taking over from a window already
connected. Exit 1 on a failure.

The daemon's pid is in `~/.offsite/offsited.pid`, and a second `run` refuses to start while it is
alive. When the engine exits, the daemon starts it again after 1 s (doubling up to 30 s), reopens
the saved tabs and tells the next client why. After 5 exits in 10 minutes it gives up (the service
manager may then restart the whole daemon). SIGTERM or Ctrl-C shuts the engine down with it.

## Options

| Flag | Default | What |
|---|---|---|
| `--listen HOST:PORT` | `127.0.0.1:7330` | Address to accept clients on (loopback only) |
| `--tailscale` | off (on in the installed service) | Also listen on this machine's Tailscale address, same port |
| `--allow-remote-listen` | off | Permit a non-loopback `--listen` |
| `--engine blood\|chromium` | `blood` | Which engine renders pages |
| `--blood-browser PATH` | `blood-browser` on `PATH` (`offsite serve` also looks in `~/.local/bin` and downloads it otherwise) | Blood Browser binary |
| `--engine-port N` | `9222` | Loopback port of Blood Browser's CDP server |
| `--engine-arg ARG` | none | Extra argument for `blood-browser serve --cdp` (repeatable) |
| `--frames screencast\|screenshot` | per engine | How frames are captured (Blood: screenshot until screencast is verified) |
| `--chrome PATH` | `chrome-headless-shell` on `PATH` | Chromium binary (needs `--engine chromium`) |
| `--profile DIR` | `~/.offsite/profile` | Engine profile (cookies, logins) |
| `--token-file PATH` | `~/.offsite/token` | Shared secret; created when missing |
| `--db PATH` | `~/.offsite/offsite.db` | State database: open tabs, history, bookmarks |
| `--allow-downloads` | off | Let pages download files; they stay on the server until the client exports one |
| `--downloads DIR` | `~/.offsite/downloads` | Where downloaded files are kept |
| `--fresh` | off | Ignore the saved tabs and start with one tab at `--url` |
| `--allow-private` | off | Let pages reach loopback, private, link-local and tailnet addresses (local test pages only) |
| `--size WxH` | `1280x800` | Viewport until a client sends its own |
| `--quality 1-100` | `70` | Starting and highest JPEG quality |
| `--no-adapt` | off | Hold JPEG quality fixed (for measurements) |
| `--no-soft-input` | off | Keep Retina frames at full resolution while you scroll, type, click or drag; by default they drop to 1x until 250 ms after the last input ([how](docs/architecture.md#soft-input)) |
| `--device-scale 1\|2` | 2 on macOS, 1 elsewhere | Pixel density the engine renders at |
| `--url URL` | `about:blank` | Start page: the first tab when none are saved, and new tabs |
| `--search URL` | `https://duckduckgo.com/?q=%s` | Search page for address-bar search terms; `%s` becomes the encoded terms |
| `--max-tabs N` | `5` | Most tabs open at once (1–50) |
| `--idle-timeout MIN` | `120` | Free live pages after this long with no client, reopening them on connect (0 = never) |
| `--no-sandbox` | off | Containers only; never on the Mac |
| `--config PATH` | `~/.offsite/config.json` if present | Read settings from this JSON file first |
| `--log PATH` | `~/.offsite/offsited.log` | Where `start` writes output and `logs` reads |
| `--pid-file PATH` | `~/.offsite/offsited.pid` | The running daemon's pid, for `stop` and `status` |

Environment:

| Variable | Side | What |
|---|---|---|
| `OFFSITE_TOKEN` | client | Token to use instead of `~/.offsite/token` |
| `OFFSITE_ADDR` | client | Default address for `connect` |
| `OFFSITE_SSH` | client | Replaces the `ssh` program (a wrapper adding options) |
| `OFFSITE_TAILSCALE` | both | The `tailscale` program, when it is not on `PATH` or in `/Applications/Tailscale.app` |
| `OFFSITE_TRACE_EVENTS=1` | client | Log the window's raw host events |
| `OFFSITED_TRACE_CDP=1` | daemon | Log every CDP command sent (includes URLs: debugging only) |

## Configuration

Settings can live in `~/.offsite/config.json` (or `--config PATH`): one JSON object whose keys are
the flag names without dashes. Switches take `true`/`false`, `engine-arg` takes a list. Command-line
flags override it; an unknown key or wrong type is refused.

```json
{
  "engine": "chromium",
  "chrome": "/Applications/chrome-headless-shell/chrome-headless-shell",
  "max-tabs": 5,
  "idle-timeout": 120,
  "allow-downloads": false
}
```

## Using the window

Shortcuts use Cmd on macOS, Ctrl on Linux:

| Keys | Action |
|---|---|
| L | Edit the address (Enter goes, Escape cancels) |
| [ / ] / R | Back / forward / reload (while disconnected, R reconnects now) |
| . | Stop loading |
| C | Copy the page's selection to this machine's clipboard |
| V | Paste this machine's clipboard into the page |
| X | Copy the selection here, then cut it in the page |
| Shift+S | Save the newest download to this machine (it stays on the server too) |
| D | Bookmark the page or remove its bookmark (same as clicking ☆/★) |
| T | New tab, with the address ready to type |
| W | Close the tab |
| 1–8 / 9 | Show that tab / the last tab |
| Ctrl+Tab / Ctrl+Shift+Tab | Next / previous tab |
| Shift+I | Flip the window over to the link inspector and back (Escape also flips back) |

- **Address bar:** the box under the tabs. A blank tab (including the one the window opens on)
  puts the cursor there, so you can type straight away; elsewhere click it or press Cmd+L. Type,
  then Enter. It takes an address or search terms. Text with a scheme (`https://`, `about:`), or
  whose host is `localhost`, an IP address, has a port, or has a dot between labels (`example.com`,
  `node.js`) opens as an address. Anything else, including text with spaces, is searched on the
  daemon's `--search` page. A leading `?` always searches.
- **Suggestions:** while editing, matching bookmarks (★) and history appear below; Up/Down pick,
  Enter or a click opens. An empty address lists bookmarks and recent pages.
- **Tabs and toolbar:** click a tab to show it, × closes it, + opens one. The button after the
  star reloads (↻), or stops (✕) while loading; a loading tab shows ◌. The ⇄ Inspect button after
  it flips the window over to the link inspector.
- **Link inspector:** the back of the window. It turns over like a card and shows, live and
  colour-coded, what crosses the encrypted link: every message each way with its size (repeats
  folded), rates and totals in and out, frames, fps, JPEG quality, round trip, a minute of
  history, and, from the server, each request its browser made to the internet (method, type,
  status, bytes; blocked ones marked). Page input is paused while it shows. It stores nothing:
  typed text appears as a byte count, the page's own address as its host, and the server sends its
  requests (without query strings) only while the inspector is open. A server older than 0.1.5
  sends no requests; the link side still works.
- **Where the page runs:** the address starts with a `via mac-mini` chip naming the machine
  that loads and renders it; its dot is green while connected, amber while connecting and red
  when the connection is lost. The shown tab has the same teal accent.
- **Scrolling:** the page moves the moment you scroll, before the server's frame arrives: the
  client shifts the frame on screen by the amount sent, and frames take over as they show the
  page there. A strip the shift uncovers stays dark until then. At the end of a page the
  shift springs back; where the wheel scrolls a panel or map inside the page rather than the
  page, it is off for that page. `offsite --no-local-scroll` turns it off.
- **Status line:** drawn by the client, never by the page: the round trip to the server
  (green under 40 ms, amber under 120 ms, red beyond), then the engine. A failed navigation
  says why (`could not open the page: net::ERR_NAME_NOT_RESOLVED`) and keeps the failed address
  in the bar.
- **Answers:** every action (navigate, tab, bookmark, copy, save) is answered by the daemon. A
  refusal shows why, and an action unanswered after 10 s is reported rather than forgotten. A
  click or keypress that lands just as a tab switch or resize takes effect is dropped instead of
  hitting a page you never saw.
- **Disconnects:** the last frame stays under a "Disconnected" panel while the client retries (0.5 s
  doubling to 5 s; Cmd+R retries now). Input is dropped, not queued, and nothing falls back to a
  local browser. A bad token or BYE ends the client with exit status 1.

Every other key and chord goes to the page.

## Tabs, sessions and downloads

- **Sessions:** the engine outlives client connections, so a reconnecting client finds the page as
  it left it. The newest client wins; the one it replaces gets BYE and exits.
- **Saved tabs:** open tabs are saved to a SQLite file (`--db`) and reopened in order on the next
  start, each scrolled back to where it was (as last shown). The same file keeps history and
  bookmarks. The profile keeps cookies and logins. What lives only in the page (a half-filled
  form, a video's position, a tab's back/forward history) starts over.
- **Limits:** at most `--max-tabs` tabs; extra tabs are refused and extra popups closed with a
  notice. After `--idle-timeout` minutes with no client, live pages are freed (their addresses are
  kept) and reopened on the next connect.
- **Downloads:** off unless `--allow-downloads`. When on, files land and **stay on the server**;
  nothing reaches the client until you press Shift+Cmd+S, which streams the newest one into
  `~/Downloads` (or the client's `--downloads DIR`).

How the protocol, the daemon loop, tabs and downloads work in detail:
[docs/architecture.md](docs/architecture.md). What each engine supports:
[docs/engine-capabilities.md](docs/engine-capabilities.md).

## Privacy

The server fetches every page, so sites and their trackers see the server's address, never the
client's. The client machine's network sees only the encrypted connection to the server (TLS inside
Tailscale or SSH): no DNS lookups, no connections to sites, no cookies. The client receives frames plus the current tab's URL
and title (and, only while the link inspector is open, the addresses the server's browser
requests, trackers included, without query strings), keeps them in memory only, and writes no history, cache or cookies. History, bookmarks
and tabs live in the server's database. Neither side logs URLs or titles. The link inspector
(Cmd+Shift+I) shows this split as it happens, and keeps what it shows in memory only.

Limits:

- Anything that can see the screen or the client process can see the page: screen recording, an
  MDM agent or device administrator, accessibility tools, swap or a memory dump. Hiding activity
  from the machine's administrator is not a goal. TLS keeps network-level observers on the client
  machine (a network filter or endpoint agent reading app traffic, a capture on the Tailscale
  interface) from reading the connection; they still see that it exists, and when and how much.
- Clipboard copies, and downloads you explicitly save, land on the client.

## Security

The daemon listens on loopback and, with `--tailscale`, on the machine's Tailscale address, where
WireGuard encrypts every connection and only devices on your tailnet can reach it. It never
listens on a plain LAN address (a non-loopback `--listen` is refused without
`--allow-remote-listen`). Over SSH, OpenSSH encrypts and authenticates the tunnel.

Inside that, the whole Offsite connection is TLS 1.3 from the first byte, so nothing on either
machine below the two programs can read it (WireGuard and SSH decrypt on the machine itself). There
are no certificate files: both ends derive the same certificate authority from the token, and the
daemon issues itself a certificate from it at start, so only a server holding your token passes
the client's check. A device without the token yet (its first Tailscale connection, pairing)
connects on a fixed public CA instead: still encrypted against anyone only reading, but not proof
of who the server is, so the client never sends a token over it. The client also falls back to
that when the server fails the token check (a rotated token), without its token; a device of the
server's own Tailscale user is then handed the new one. Rotating the token (`offsited token
rotate`) rotates the TLS keys.

> [!WARNING]
> The TLS implementation is Blood's `pkg/tls`, which its authors describe as pre-alpha and
> unaudited. It is a layer on top of WireGuard or SSH, which remain the audited protection between
> the machines.

Who gets in:

- **Devices of the server's own Tailscale account:** the daemon asks `tailscale whois` who owns
  the connecting address, and lets in devices owned by the same login as the server, handing
  them the token. Tailnet ACLs still decide which devices can reach the port at all.
- **Anyone else on the tailnet** (shared machines, other accounts): needs the token, which they
  get by pairing. `offsited pair` writes a 6-digit code next to the token (mode 0600, valid 5
  minutes); the first PAIR attempt removes it, right or wrong, so a code cannot be guessed.
- **Over SSH or on the same machine:** needs the token (`~/.offsite/token`, mode 0600), fetched
  over SSH on first use.

Tokens are compared in constant time, connections that don't finish the handshake within 5 s are
dropped, and oversized or malformed messages close the connection.

## Destination policy

The browser runs on the server, so a page could otherwise reach the server's own services, its LAN,
the tailnet or a cloud metadata endpoint. Every request (redirects, subresources and `fetch()`
included) is paused by CDP `Fetch` interception and checked; typed URLs are checked before
navigating. Refused:

- schemes other than http(s) and ws(s) (`file:`, `chrome:`, `javascript:`, `ftp:`); `about:blank`,
  `data:` and `blob:` are allowed
- `localhost`, 127.0.0.0/8, `::1`, 0.0.0.0
- 10/8, 172.16/12, 192.168/16, fc00::/7, and IPv4-mapped forms of these
- 169.254/16 (link-local and cloud metadata), fe80::/10
- 100.64/10 and fd7a:115c:a1e0::/48 (Tailscale), `*.ts.net`
- `*.local`, `*.internal`, `*.lan`, `*.home.arpa`, and single-label names like `router`

A blocked page shows `blocked: …` in the status line. `--allow-private` turns the address checks off
for local test pages.

> [!NOTE]
> Hostnames are judged by name, not by the address they resolve to, so a public name that resolves
> to a private address (DNS rebinding) gets through. On a server where that matters, also firewall
> private ranges for the daemon's user.

## Requirements

- Blood 0.0.30 and Clang 20 or newer (Clang 17 fails: Blood's IR uses intrinsics without declaring
  them). On macOS the build defaults to the Xcode clang; elsewhere set `BLOOD_CC`.
- An engine on the server: `chrome-headless-shell` (downloaded by `offsite serve`) or `blood-browser`.
- Tailscale on both machines, or SSH from client to server (Remote Login on macOS) with keys.
- On Linux, the window client also needs desktop headers and wgpu-native v29:

```sh
sudo apt install libxkbcommon-dev libwayland-dev libxcb-randr0-dev libfontconfig-dev \
                 libfreetype-dev libharfbuzz-dev libvulkan-dev mesa-vulkan-drivers
# wgpu-native v29.0.1.1 (github.com/gfx-rs/wgpu-native): headers into /usr/local/include/webgpu,
# libwgpu_native.so into /usr/local/lib, then `sudo ldconfig`.
```

Building:

```sh
export BLOOD_CC=/path/to/clang-20
make all           # both binaries + the unit tests (scripts/build.sh)
make daemon        # only bin/offsited (all the server needs)
make client        # only bin/offsite
make test          # unit tests only
make install       # both binaries into PREFIX/bin (default ~/.local/bin); make uninstall removes them
make help          # every target: check, lint, app, install-daemon, uninstall-daemon, clean
```

`offsite serve` installs a launchd agent (`~/Library/LaunchAgents/dev.offsite.offsited.plist`) on
macOS or a systemd user unit on Linux, running the `offsited` next to it. From a checkout,
`make install-daemon` copies `bin/offsited` to `~/.local/bin` and runs `offsited serve` with `ARGS`. Toolchain quirks on Linux: [docs/toolchain.md](docs/toolchain.md).

## Troubleshooting

- **Start here:** `offsite doctor mac-mini` on the client, `offsited doctor` on the server.
- **Something on the server:** `offsited doctor`, `offsited status`, `offsited logs -f`.
- **"offsited refused the connection: bad token":** after `offsited token rotate`, `ssh:HOST`
  clients fetch the new token on their own; otherwise copy `~/.offsite/token` again.
- **"protocol version N, daemon speaks M":** the client and daemon are from different releases;
  update both by running the install script again on each.
- **"this device is not paired":** it belongs to another Tailscale account than the server; run
  `offsited pair` on the server, then `offsite pair HOST CODE`.
- **"HOST is not on your tailnet; trying ssh:HOST":** Tailscale isn't running on the client, or the
  name doesn't match the server's machine or MagicDNS name (`tailscale status` lists them).
- **"cannot reach offsited":** check that the daemon runs with `--tailscale` (`offsited status`
  shows its tailnet address) or, over SSH, that `ssh mini true` works without a prompt.
- **"native window host unavailable" on Linux:** the desktop headers or wgpu-native are missing
  (see [Requirements](#requirements)).
- **The search page shows an error or a captcha:** some search engines refuse datacenter and cloud
  addresses, and the search runs from the server's address. Pick another with
  `--search 'https://www.bing.com/search?q=%s'` (or `"search"` in the config).
- **A page on your local network is blocked:** by design; see
  [Destination policy](#destination-policy).

## Limitations

- **No audio.** Screencast has no sound.
- **Bandwidth.** CDP screencast sends a full JPEG per changed frame. Adaptive quality helps, but
  scrolling still needs roughly 10–20 Mbit/s at quality 25. Damage regions or a video codec are the
  real fix. Measurements: [docs/results.md](docs/results.md).
- **Kernel buffering.** The send queue sees backpressure only once the kernel's socket buffers fill,
  so quality reacts a second or two late. TCP_NODELAY is not set (Blood's std has no `setsockopt`).
- **Not tested on a real tailnet.** Tailscale discovery, `whois` and pairing were tested against a
  stand-in `tailscale` command; IPv4 only.
- **Not tested on macOS.** Retina, the macOS editing commands, trackpad momentum and IME composition
  are written but unverified. Typing uses a US key layout for DOM `code`s.
- **Linux hosts send printable keys as text only**, so key repeat shows as repeated presses.
- **Titles are polled** once a second; headless Chromium does not report script title changes.
- **Connect is blocking.** A server that drops packets freezes the window for up to 5 s per attempt.
- **Tab history is not saved.** A restored tab reloads its URL with an empty back/forward list.

## License

MIT. See `LICENSE`.
