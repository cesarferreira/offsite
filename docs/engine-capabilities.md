# Engine capabilities

elsewhered drives its engine over the Chrome DevTools Protocol (CDP). Two engines are supported,
and the engine is always chosen by name: `--engine blood` (the default) or `--engine chromium`.
A running daemon never switches engines, and nothing falls back from one engine to the other.

| | Blood Browser | Chromium (`chrome-headless-shell`) |
|---|---|---|
| Status | Experimental. Controlled test pages and non-sensitive public pages only | Maintained |
| Started as | `blood-browser serve --cdp [--engine-arg …]` | `chrome-headless-shell --headless=new --remote-debugging-port=0 …` |
| DevTools endpoint | `GET http://127.0.0.1:<--engine-port, 9222>/json/version` → `webSocketDebuggerUrl` (must be loopback) | `DevToolsActivePort` in the profile |
| Frames | `Page.captureScreenshot` polling (default); `--frames screencast` after checking | `Page.startScreencast` with acks |
| Tabs and popups | `Target.setDiscoverTargets` if accepted; otherwise only tabs the daemon opens, no popups | Target events |
| URL and title | Polled with `Runtime.evaluate` once a second | Target events, plus the same poll |
| Destination policy | `Fetch` interception if accepted; otherwise typed URLs only | Every request, redirects included |
| Downloads | Off (documented as unsupported) | With `--allow-downloads` |
| TLS for HTTPS sites | Blood's own, unaudited | Chromium's |
| Audio and video | None | No audio (screencast has no sound) |

## How capabilities are decided

`documented_capabilities` in `elsewhered/engine.blood` starts from what each engine's documentation
claims. At startup the daemon sends each feature's first command (`Target.getTargets`,
`Target.setDiscoverTargets`, `Fetch.enable`, `Browser.setDownloadBehavior`) and turns the capability
off if the engine refuses it. The result is:

- logged: `elsewhered: engine blood: experimental: controlled test pages only; frames by screenshot; no downloads`
- sent to the client in ENGINE after WELCOME. The status line then shows `blood (experimental)`, and
  the limits appear as a notice for 8 s.

When a capability is missing, the daemon falls back:

- **Without screencast**, it captures a JPEG screenshot about every 66 ms after input or a
  change. It skips captures that match the last frame and backs off to one every 500 ms on a
  still page. It only asks for a capture once the previous frame has been fully sent, so a slow
  link slows the capture rate down instead of building a queue.
- **Without Target events**, a tab is adopted when its `Target.createTarget` answer arrives and
  removed when the client closes it. Popups opened by pages are not seen.
- **Without Fetch**, only typed URLs, new-tab URLs and `--url` are checked. The daemon logs a
  warning: use controlled test pages only.

## Not verified

The Blood Browser adapter is written against upstream's documented interface. It has **not** been
run against a real `blood-browser` binary: there was none on the development machine. Before
relying on it, record the following for the pinned version:

- `serve --cdp` binds 127.0.0.1 only, on the port given by `--engine-port`. If the flags differ,
  pass them with `--engine-arg`.
- `/json/version`, `Target.createTarget`, `Target.attachToTarget` with `flatten`, and
  session-scoped commands work.
- `Page.captureScreenshot` returns JPEG at the viewport size set by
  `Emulation.setDeviceMetricsOverride`.
- `Input.dispatchMouseEvent`, `Input.dispatchKeyEvent` and `Input.insertText` have visible
  effects: links, forms, Unicode, scrolling and selection.
- History works through `Runtime.evaluate("history.back()")`.
- Whether `Page.startScreencast` delivers frames and honours acks. If it does,
  `--frames screencast` can be used.
- Whether `Fetch.enable` and `Target.setDiscoverTargets` are accepted and behave like Chromium's.
