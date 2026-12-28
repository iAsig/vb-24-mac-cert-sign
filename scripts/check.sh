#!/bin/bash
# Style check and tests. Touches neither your keychain nor your settings.
set -euo pipefail
cd "$(dirname "$0")/.."
xcrun swift-format lint --strict --recursive Package.swift Sources Tests scripts

flags=()
developer=$(xcode-select -p)
if [[ $developer == */CommandLineTools ]]; then
    # Without Xcode, Swift does not find its own testing library.
    frameworks=$developer/Library/Developer/Frameworks
    flags=(-Xswiftc -F -Xswiftc "$frameworks" -Xlinker -F -Xlinker "$frameworks"
        -Xlinker -rpath -Xlinker "$frameworks" -Xlinker -rpath -Xlinker "$developer/Library/Developer/usr/lib")
fi
swift test ${flags[@]+"${flags[@]}"}
