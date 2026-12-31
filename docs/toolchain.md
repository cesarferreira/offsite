# Toolchain notes (Blood 0.0.19 on Linux)

- **Clang:** needs 20 or newer, as above.
- **Native tests don't link:** `blood test` with the native engine fails with a thread-local
  symbol mismatch against the precompiled std archive (`__blood_arena_base`). `--engine vm` works,
  and `blood build` works.
- **Header sandbox:** C dependencies (`pkg/ui`) refuse headers outside system paths, including a
  clang resource directory under `$HOME`.
- **Linux window host:** `pkg/ui` needs the desktop headers and wgpu-native listed under Build.
  Without them `offsite connect` exits with "native window host unavailable", even for an
  offscreen (Headless) surface.
- **Inline-asm clash:** Blood compiles all C with `-fno-gnu-inline-asm`, but once the desktop headers
  exist, `pkg/ui`'s Linux host records its link libraries with inline asm (`UI_LINUX_DEP_LIB`), so
  the build fails. Local workaround: a `BLOOD_CC` wrapper that drops that one flag for `pkg/ui`'s
  `linux/*.c` only (`~/.local/llvm20/clang-blood-ui` on the test machine). This is a Blood 0.0.19
  bug to report upstream, not something to ship.
- **Chromium sandbox:** in containers, Chromium's sandbox needs user namespaces. `--no-sandbox` is
  opt-in for that case only; never use it on the Mac.
