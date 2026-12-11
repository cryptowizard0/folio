#!/bin/zsh
# Launches a built Folio.app once and prints its launch signposts: each "Launch step" and "Ready to edit", with the
# time since the kernel started the process (docs/dev/perf.md). For a cold start run `sudo purge` first.
#
#   scripts/measure-launch.sh build/Build/Products/Release/Folio.app
set -u
app="${1:?usage: $0 path/to/Folio.app}"
bundle_id=io.github.cryptowizard0.folio
log_file=$(mktemp -t folio-launch)

osascript -e "tell application id \"$bundle_id\" to quit" 2>/dev/null; sleep 2
# Full path: zsh has a builtin `log`.
/usr/bin/log stream --signpost --style compact --predicate "subsystem == \"$bundle_id\"" > "$log_file" 2>&1 &
log_pid=$!; sleep 2
open "$app"; sleep 6
osascript -e "tell application id \"$bundle_id\" to quit" 2>/dev/null; sleep 1
kill $log_pid
grep -oE "(Launch step|Ready to edit).*" "$log_file"
rm -f "$log_file"
