#!/bin/bash
# Runs the offline tests. Needs `lua` on PATH and nothing else - no client.
#
# When the shared wow-api checkout sits beside this addon (../wow-api, where
# the lint configs expect it), the UI test also gets the list of every real
# widget method, so calling one the client does not have fails here instead of
# in a raid. Without it the UI test still runs, just without that check.
set -euo pipefail

cd "$(dirname "$0")/.."

widgets="${WOW_API_DIR:-../wow-api}/vendor/ketho/Annotations/Core/Widget"
if [ -d "$widgets" ]; then
	list="$(mktemp)"
	trap 'rm -f "$list"' EXIT
	grep -rhoE "^function [A-Za-z_]+:[A-Za-z_]+" "$widgets" | sed 's/.*://' | sort -u > "$list"
	export WIDGET_METHODS="$list"
fi

status=0
for test in tests/test_*.lua; do
	echo "=== $test"
	lua "$test" || status=1
done

exit "$status"
