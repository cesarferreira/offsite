# How Offsite works

## Layout

| Path | What |
|---|---|
| `proto/` | Wire protocol (version 5) shared by both sides: typed client and daemon messages, framing, handshake; `secure.blood` is the TLS layer |
| `offsited/` | Daemon: launches Chromium, speaks CDP over WebSocket, keeps the tabs, screencasts the shown one to one authenticated client, translates input, adapts JPEG quality |
| `offsite/` | Client: `client`/`connect` (native window via `pkg/ui`), `pair`, `doctor`, `serve` and `server` (run offsited), and `probe` (headless measurement harness); `tailnet.blood` finds the server through `tailscale status` |
| `offsited/serve.blood` | `offsited serve`: downloads chrome-headless-shell from Chrome for Testing when no engine is named, and writes and (re)starts the launchd agent or systemd user unit, keeping an installed service's flags |
| `offsited/tailnet.blood` | The daemon's Tailscale address, `whois` owner checks, pairing codes |
| `scripts/` | `build.sh` (both binaries into `bin/`, unit tests), `install.sh` (curl installer: the release archive, else a source build), `release.sh` (that archive), `install-daemon.sh` (a checkout's `bin/offsited` as the service, through `offsited serve`), `make-app.sh` (macOS app) |

```
offsite (client)  --TLS over TCP: HELLO/PAIR/CHECK, MOUSE, KEY, REQ(NAV, TAB_*...), SEEN, VIEWPORT, INSPECT-->  offsited  --CDP/WebSocket-->  Chromium (headless)
                    <--TOKEN, WELCOME, FRAME, DONE/FAILED, URL, TITLE, TABS, DOWNLOAD, FILE, NET, BYE--     <--screencastFrame--
```

## Protocol

Every message is `u32 length | u8 kind | body`, with little-endian fields and length-prefixed
UTF-8 strings (`proto/lib.blood`). The client's first message must be HELLO with the protocol
version and the token (or PAIR or CHECK, below). The daemon answers WELCOME, or REJECT and closes. Unknown kinds are
skipped, so either side can add messages. A version mismatch is refused with REJECT rather than
half-understood; the current version is 5 (FRAME carries the page's scroll position).

### TLS

Since version 4 the whole stream is TLS 1.3 (`proto/secure.blood`, over Blood's `pkg/tls`), from
the first byte. Both ends derive a P-256 CA from the token (ECDSA signing is deterministic, so they
write identical certificates); the daemon issues a leaf for `offsited` from it under a key it draws
at start, and the client trusts only that CA. Without a token the client uses SNI
`bootstrap.offsited` and ALPN `offsite/4-bootstrap`, verified against a CA derived from a public
constant: encrypted, not authenticated. The daemon reads the ALPN, and never admits a connection
by token on the bootstrap CA; the client never sends one there. A client whose token no longer
verifies the server (rotated) retries on the bootstrap CA without it, so a device of the server's
own Tailscale user is handed the new token. A first byte that is not a TLS record gets a plaintext
REJECT telling an older client to update.

The daemon keeps plaintext in each client's send queue and seals it into TLS records (64 KiB at a
time) only once the previous records are in the kernel, so screencast acks still follow the
socket.

### Getting in

Over loopback (an SSH tunnel, or the same machine) HELLO must carry the token. On the Tailscale
listener (`--tailscale`) the daemon also reads the peer's address (`getpeername`) and asks
`tailscale whois` who owns it: a device of the server's own login is let in without the token,
and the daemon sends TOKEN before WELCOME so the client keeps it. Any other tailnet device sends
PAIR with a code from `offsited pair` instead of HELLO; a match (once, within 5 minutes) is also
answered TOKEN then WELCOME. TOKEN is never sent otherwise.

`offsite doctor` sends CHECK {version, token} instead: the daemon makes the same decision as for
HELLO and answers BYE("ok: how it would let you in; engine, tabs") or REJECT, then closes. CHECK
never becomes the client, so a connected window is not replaced, and it never hands out the
token. Like HELLO and PAIR, it cannot be wrapped in REQ.

### Requests

Actions (NAV, COPY, TAB_NEW, TAB_CLOSE, TAB_SELECT, BOOKMARK, EXPORT) travel inside a REQ
envelope carrying a client-chosen id. The daemon answers DONE(id) once the engine has answered the
command it sent for it, or FAILED(id, why) when it refused it (blocked address, tab limit, no such
tab) or the engine reported an error (for a navigation: `could not open the page: net::…`).
Requests are never resent: the client forgets unanswered ones when the connection drops, and says
so in the status line if one goes 10 s without an answer.

### Link inspector

INSPECT(on) (kind 20) turns the daemon's request feed on or off for the connected client. While
on, the daemon enables CDP's Network domain in every tab (and in tabs attached later) and turns
`requestWillBeSent`, `responseReceived`, `loadingFinished` and `loadingFailed`, plus requests its
policy blocks in `Fetch.requestPaused`, into NET (kind 83) batches of {state (sent, done, failed,
blocked), status, bytes, method, URL, resource type}, sent at most every 250 ms (`offsited/netfeed.blood`).
URLs lose their query string and fragment, and a `data:` URL keeps only its type, before they are
kept. A new client, or the client leaving, turns the feed off; nothing from it is logged. The
client draws the inspector from these and from its own counts of every message it sends and
receives (`offsite/inspect.blood`, `inspect_view.blood`); older daemons skip INSPECT as an unknown kind.

An address typed right after opening a tab (Cmd+T, type, Enter) can reach the daemon before the
new tab exists. It is held and loads in the new tab once that is shown, not in the tab that
happened to be shown when it arrived.

### Stale input

Each FRAME names the tab it shows and the viewport revision it was rendered at. The daemon bumps
the revision whenever the page is resized; a frame still at the old size keeps the old revision
(for up to 1 s, so an engine that rounds sizes differently cannot block input). When the frame on
screen changes, the client sends SEEN(tab, rev) before its next input. Presses, moves, wheel and
typing aimed at a frame of another tab or revision are dropped: a click made as a tab switch or
resize lands would otherwise hit something the user never saw. Releases (mouse and key up) always
pass, so nothing is left held down. Before the first SEEN all input is taken, which keeps simple
tools such as `offsite probe` working.

## Daemon loop

The daemon is one thread with one poll loop over the listener, the DevTools socket, signals and
every client socket. Client sockets are non-blocking with a send queue. A screencast frame is
acked to Chromium only once the queue has handed it to the kernel, so a slow link slows Chromium
down instead of piling up frames, and input is still read while a frame is on the wire.

### Local scroll

Each FRAME carries the page's vertical scroll position when it was taken (the screencast's
`scrollOffsetY`, in CSS pixels). When the user scrolls, the client moves the frame on screen by
the amount it sent (`offsite/scroll.blood`, the lead), so the page answers the wheel at once
rather than a round trip and a Chromium frame later. Each frame that shows the page further
along shrinks the lead by that much. A lead no frame follows for the round trip plus 150 ms is
dropped: if no frame came, the page is at its end, which is remembered so later scrolling stops
there; if frames came and the page did not move, the wheel scrolls something inside the page (a
panel, a map) and local scroll is off for that page. A new page, tab or viewport size starts
over. Over Wi-Fi to a Mac mini, frames trailed the wheel by 300 px (p50) while scrolling
steadily, which the lead covers. `offsite --no-local-scroll` turns it off.

### Soft input

For a Retina client (scale 2) the screencast normally encodes frames at 2x. While the user
scrolls, types, clicks or drags (pointer moves with no button held do not count), the daemon
restarts the screencast with 1x `maxWidth`/`maxHeight`: Chromium still renders the page at 2x
(`devicePixelRatio` does not change, so the page neither relayouts nor refetches images) but
encodes a quarter of the pixels. 250 ms after the last such input it restarts at 2x, which sends
one sharp frame. Measured over Wi-Fi to a Mac mini (`offsite probe --scale 2`): click to frame
50-54 ms became 39-41 ms, scrolling 41-54 fps at 115-161 Mbit/s became 51-57 fps at 57-64
Mbit/s, and the sharp frame arrives about 330 ms after scrolling stops. `--no-soft-input` turns
it off.

## Tabs

Each tab is a Chromium page target with its own CDP session on the one DevTools socket; only the
shown tab is screencast. Tabs the client opens (TAB_NEW) and popups (`target=_blank`,
`window.open`) both arrive as `Target.targetCreated`, are attached, and are shown, as a browser
does. Closing the shown tab shows its right-hand neighbour (else the left); closing the last tab,
from the client or by `window.close()`, opens the start page. TABS lists every tab after each
change.

## Downloads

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

## Reconnects

Chromium outlives client connections, so a reconnecting client finds the page as it left it. The
newest authenticated client wins, so a laptop that lost its network can reconnect at once; the
client it replaces gets BYE and exits instead of fighting back.

The client reconnects on its own when the connection drops or the daemon restarts. It keeps the
window and the last frame on screen under a "Disconnected" panel, retries after 0.5 s, doubling up
to 5 s (Cmd+R retries at once), and sends its viewport again once it is back. While disconnected,
page input is dropped, not queued: nothing typed or clicked then reaches a page later, and nothing
falls back to a local browser. A REJECT (bad token, wrong version) or a BYE ends the client
with exit status 1, since retrying would not help. The
profile directory (default `~/.offsite/profile`) keeps cookies and logins between daemon runs.

## Saved state

The open tabs (URL, title, which one is shown, and how far down the page it was scrolled when
last shown, from the screencast's `scrollOffsetY`) are saved to a SQLite file (`--db`, default
`~/.offsite/offsite.db`) at most once a second after a change, and at shutdown. The next
start reopens them in order and shows the same tab. A reopened page is scrolled back once it is
at its saved address and loaded (tried when the tab is attached, when its address is reported
and when its load ends, since a page that loads at once finishes before its events are heard),
and again after 0.5 s and 1.5 s for pages that lay out late, unless the user scrolled meanwhile;
a position no load picks up within 30 s is dropped. Tabs freed by the idle timeout come back
the same way. The file is written by `pkg/bsqlite` and is a
normal SQLite 3 database, readable with `sqlite3`. Titles of background tabs are refreshed by
polling one tab a second, since headless Chromium does not report them. The same file keeps
history (each http(s) page shown, with its title) and bookmarks, which feed the omnibar's
suggestions (SUGGEST / SUGGESTIONS) and the bookmark star (BOOKMARK / BOOKMARKED).

## Limits

At most `--max-tabs` tabs (default 5) are open at once: a new tab past that is refused with
`tab limit reached`, and a popup past it is closed with a notice. After `--idle-timeout` minutes
(default 120) with no client connected, the daemon frees the live pages (their JavaScript state and
memory go) but keeps their addresses, saved like any tab list; the next client that connects gets
them reopened. Pages keep running for as long as a client stays connected or until that timeout.

## Keys

Every other key and chord goes to the page. Cmd is sent as the platform's shortcut key: Meta when
Chromium runs on macOS, Ctrl elsewhere. On macOS the daemon also sends the editing command
(select all, undo, word and line movement) that headless Chromium would otherwise take from the
missing menu bar.
