#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
target="${1:-/Applications}/Darter.app"

version() {
    /usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$1/Contents/Info.plist"
}

codesign --verify --strict Darter.app
candidate=$(version Darter.app)
if [[ -e "$target" ]]; then
    installed=$(version "$target")
    # Compare release components numerically. A higher build cannot override a downgrade.
    if ! awk -v old="$installed" -v new="$candidate" 'BEGIN {
        if (old !~ /^[0-9]+([.][0-9]+)*$/ || new !~ /^[0-9]+([.][0-9]+)*$/) exit 1
        n = split(old, a, "[.]")
        split(new, b, "[.]")
        for (i = 1; i <= n; i++)
            if (a[i]+0 != b[i]+0) exit (a[i]+0 > b[i]+0)
    }'; then
        echo "Refusing to replace Darter $installed with $candidate." >&2
        exit 1
    fi
fi
if pgrep -x Darter >/dev/null; then
    echo "Quit Darter before installing." >&2
    exit 1
fi
ditto Darter.app "$target"
codesign --verify --strict "$target"
echo "Installed Darter $(version "$target")"
