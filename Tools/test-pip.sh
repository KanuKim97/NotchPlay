#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build
sed '/^let app = NSApplication.shared/,$d' Sources/main.swift > .build/AppForTests.swift
sources=()
for source in Sources/*.swift; do
    if [[ "$source" != Sources/main.swift ]]; then sources+=("$source"); fi
done
swiftc -swift-version 6 -module-cache-path .build/modules .build/AppForTests.swift "${sources[@]}" Tools/PiPTests.swift -o .build/pip-tests
.build/pip-tests
if [[ "${1:-}" == "--lifecycle" ]]; then
    swiftc -swift-version 6 -module-cache-path .build/modules .build/AppForTests.swift "${sources[@]}" Tools/PiPLifecycle.swift -o .build/lifecycle
    .build/lifecycle
fi
if [[ "${1:-}" == "--window" ]]; then
    swiftc -swift-version 6 -module-cache-path .build/modules .build/AppForTests.swift "${sources[@]}" Tools/PiPWindowTest.swift -o .build/window-test
    .build/window-test
fi
if [[ "${1:-}" == "--controls" ]]; then
    swiftc -swift-version 6 -module-cache-path .build/modules .build/AppForTests.swift "${sources[@]}" Tools/PlayerBarTest.swift -o .build/controls-test
    .build/controls-test
fi
if [[ "${1:-}" == "--inputs" ]]; then
    swiftc -swift-version 6 -module-cache-path .build/modules .build/AppForTests.swift "${sources[@]}" Tools/InputTest.swift -o .build/input-test
    .build/input-test "${2:-}"
fi
if [[ "${1:-}" == "--onboarding" ]]; then
    swiftc -swift-version 6 -module-cache-path .build/modules .build/AppForTests.swift "${sources[@]}" Tools/OnboardingTest.swift -o .build/onboarding-test
    .build/onboarding-test
fi

if [[ "${1:-}" == "--privacy" ]]; then
    for name in PendingPlaybackTest HiddenHandoff; do
        swiftc -swift-version 6 -module-cache-path .build/modules .build/AppForTests.swift "${sources[@]}" "Tools/$name.swift" -o ".build/$name"
        ".build/$name"
    done
    node Tools/Browser.cjs
    swiftc -swift-version 6 -module-cache-path .build/modules Sources/Link.swift Sources/Handoff.swift Tools/Requests.swift -o .build/requests
    .build/requests
fi
