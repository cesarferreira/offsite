# The README's header GIF. Re-record from the repository root after `make daemon`:
#
#   OFFSITE_DEMO_CHROME=/path/to/chrome-headless-shell k7 docs/demo.tape
#
# (add OFFSITE_DEMO_NO_SANDBOX=1 inside a container). It uses a throwaway HOME, so your own
# ~/.offsite is never touched, and stops the daemon at the end.
Output docs/offsite.gif
Require chmod

Set Width 1200
Set Height 700
Set FontSize 18
Set Theme "Catppuccin Mocha"
Set Frame "macos"
Set Title "offsited"
Set Background "sonoma"
Set TypingSpeed 45ms

Hide
Type `export HOME="$(mktemp -d)" PATH="$PWD/bin:$PATH"; mkdir -p ~/.offsite ~/bin && chmod 700 ~/.offsite && ln -s "$OFFSITE_DEMO_CHROME" ~/bin/chrome-headless-shell`
Enter
Wait
Type `printf '{"engine": "chromium", "chrome": "%s/bin/chrome-headless-shell"%s}\n' "$HOME" "${OFFSITE_DEMO_NO_SANDBOX:+, \"no-sandbox\": true}" > ~/.offsite/config.json; offsited token rotate >/dev/null; clear`
Enter
Wait
Show

Type "offsited doctor"
Sleep 300ms
Enter
Wait
Sleep 2.5s

Type "offsited start"
Sleep 300ms
Enter
Wait@30s
Sleep 1.5s

Type "offsited status"
Sleep 300ms
Enter
Wait
Sleep 3s

Hide
Type "offsited stop >/dev/null"
Enter
Wait@20s
