# Elsewhere: Phase 0 spike

A browser on one computer, viewed and driven from another. The Chromium engine runs on the
server (the Mac mini), inside `elsewhered`. The client (`elsewhere`) receives JPEG frames and sends
mouse and keyboard input back. Both are written in [Blood](https://github.com/anomalyco/blood).

This is a feasibility spike, not a product. It answers one question: is Blood plus Chromium over
CDP good enough to build on?

## Layout

| Path | What |
|---|---|
| `proto/` | Wire format shared by both sides: length-prefixed messages, frame header, stream decoder |
| `elsewhered/` | Daemon: launches Chromium, speaks CDP over WebSocket, screencasts to one TCP client, translates input |
| `elsewhere/` | Client: `probe` (headless measurement harness) and `connect` (native window via `pkg/ui`) |

```
elsewhere (client)  --TCP: CMD lines-->  elsewhered  --CDP/WebSocket-->  Chromium (headless)
                    <--FRAME / INFO / PONG--         <--screencastFrame--
```

Chromium outlives client connections, so a reconnecting client finds the page as it left it. The
profile directory (default `~/.elsewhere/profile`) keeps cookies and logins between daemon runs.

## Build

You need Blood 0.0.19 and Clang 20 or newer. Clang 17 fails: Blood's IR uses intrinsics without
declaring them.

```sh
export BLOOD_CC=/path/to/clang-20
(cd elsewhered && blood build -o ../bin/elsewhered)
(cd elsewhere  && blood build -o ../bin/elsewhere)
blood test --engine vm          # 9 unit tests: wire format, input -> CDP, host events -> commands
```

On Linux the window client also needs desktop headers and wgpu-native v29, plus one compiler
workaround (see Toolchain notes):

```sh
sudo apt install libxkbcommon-dev libwayland-dev libxcb-randr0-dev libfontconfig-dev \
                 libfreetype-dev libharfbuzz-dev libvulkan-dev mesa-vulkan-drivers
# wgpu-native v29.0.1.1 (github.com/gfx-rs/wgpu-native): headers into /usr/local/include/webgpu,
# libwgpu_native.so into /usr/local/lib, then `sudo ldconfig`.
```

## Run

On the server:

```sh
bin/elsewhered --chrome "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" \
               --listen 100.x.y.z:7878          # the Mac mini's Tailscale IP
```

Flags: `--listen HOST:PORT` (default `127.0.0.1:7878`), `--chrome PATH`
(default `chrome-headless-shell` on `PATH`), `--profile DIR`, `--size WxH` (default 1280x800),
`--quality 1-100` (JPEG, default 70), `--url URL`, `--no-sandbox` (containers only; see below).
SIGTERM or Ctrl-C shuts Chromium down with the daemon.

On the client:

```sh
bin/elsewhere connect 100.x.y.z:7878              # native window
bin/elsewhere probe --addr 100.x.y.z:7878 [--quality Q] [--out DIR] https://example.com ...
```

Window shortcuts (Cmd on macOS, Ctrl on Linux): **L** edit the address (Enter goes, Escape
cancels), **[** back, **]** forward, **R** reload.

The connection is plain TCP with no authentication. Bind it only to a Tailscale or loopback
address.

## Phase 0 results

Measured on a Linux x86-64 VM (8 cores), with daemon, Chromium and client all on one host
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
- **Retina.** Frames are 1x CSS pixels; on a Retina display they are upscaled and soft. Pass
  `deviceScaleFactor: 2` and size the frames for it.
- **The daemon loop polls.** It waits up to 0.5 ms on the CDP socket, then checks the client
  socket. Phase 1 should wait on both at once: `http.WsClient` is sans-I/O, so the daemon can own
  the socket and poll both file descriptors.
- **Input is basic.** Single clicks only (no double-click counting), named keys plus text, no
  modifier keys sent to the page, no IME composition, no clipboard, no window resizing. Ctrl/Cmd
  chords other than the four shortcuts are swallowed, so copy, paste and select-all don't reach
  the page.
- **No reconnect.** The client exits when the connection drops (Phase 2).
- **One tab, one client at a time.** A second client waits until the first disconnects.
- **No authentication or encryption** of its own. It relies on Tailscale.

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
