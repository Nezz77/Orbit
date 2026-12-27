#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
swiftc -swift-version 5 -module-cache-path .build/modules \
    Sources/Vendor/Textream/SpeechTextAlignment.swift Sources/Teleprompter/VoiceScriptMatcher.swift \
    Tests/Teleprompter/VoiceMatcherTests.swift -o .build/voice-tests
.build/voice-tests
