# Measurements

Results from the feasibility spike (Phase 0) and the first full build (Phase 1), kept for reference.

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

`offsite connect` opened a real X11 window. Driven with `xdotool` and checked by screenshot:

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
