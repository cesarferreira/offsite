# Toolchain notes (Blood 0.0.30 on Linux)

Checked on Linux x86_64 with Blood 0.0.30 and Clang 20. Items marked *not re-checked* were last
seen on Blood 0.0.19 and have not been tried on 0.0.30 yet.

- **Clang:** needs 20 or newer, as above. Blood 0.0.30 itself only needs Clang 16+ on x86_64, and
  Clang 18+ (Apple Clang 17+) on non-Windows AArch64, so 20 is this project's own floor.
- **Upgrading from 0.0.19:** two manifest changes were needed. Every `Grant` in `workspace.blood`
  needs `source: .Blood`, and `offsited` must grant `bsqlite` the `.Random` capability. Re-lock with
  `blood pkg update`. Manifests that pin a toolchain below 0.0.30 need `BLOOD_TOOLCHAIN=local`.
- **Native tests link:** `blood test` with the native engine now links and runs (on 0.0.19 it failed
  with a thread-local symbol mismatch, `__blood_arena_base`). `scripts/build.sh` still runs the
  tests that don't touch files on `--engine vm`, and only `store_tests` and `save_tests` natively.
- **Header sandbox:** still present on 0.0.30. C dependencies (`pkg/ui`) refuse headers outside
  system paths, including a clang resource directory under `$HOME` (`~/.local/llvm20` on the test
  machine). `blood build` of the client and native tests that reach `pkg/ui` fail with "outside
  package root". Use a Clang whose resource directory is a system path. *Not re-checked past this
  error:* the two items below.
- **Linux window host:** `pkg/ui` needs the desktop headers and wgpu-native listed under Build.
  Without them `offsite connect` exits with "native window host unavailable", even for an
  offscreen (Headless) surface. *Not re-checked.*
- **Inline-asm clash:** Blood compiles all C with `-fno-gnu-inline-asm`, but once the desktop headers
  exist, `pkg/ui`'s Linux host records its link libraries with inline asm (`UI_LINUX_DEP_LIB`), so
  the build fails. Local workaround: a `BLOOD_CC` wrapper that drops that one flag for `pkg/ui`'s
  `linux/*.c` only (`~/.local/llvm20/clang-blood-ui` on the test machine). Its path glob matches
  `*/.blood/pkgs/*`, but 0.0.30 unpacks packages under the Blood cache, so the wrapper needs
  updating too. This is a Blood bug to report upstream, not something to ship. *Not re-checked.*
- **Cache and toolchain permissions:** Blood ignores a cache directory that is group- or
  other-writable (`~/.cache/blood`) and falls back to `/tmp/blood-cache-<uid>`. An unpacked
  toolchain that is group- or other-writable can't read its own guide. Fix both with `chmod go-w`.
- **Chromium sandbox:** in containers, Chromium's sandbox needs user namespaces. `--no-sandbox` is
  opt-in for that case only; never use it on the Mac.
