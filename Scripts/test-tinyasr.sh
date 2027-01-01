#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
swiftc -parse-as-library -target "$(uname -m)-apple-macosx26.0" -module-cache-path .build/modules \
    -I Vendor/TinyASR Sources/Workspace/OrbitStorage.swift Sources/Vendor/Textream/SpeechTextAlignment.swift \
    Sources/Teleprompter/{TinyASRModels,TinyASRSpeech,SpeechAudioConverter,VoiceScriptMatcher}.swift \
    Tests/Teleprompter/TinyASRTests.swift Vendor/TinyASR/libtinyasr.a -o .build/tinyasr-tests
if [[ ${1:-} == --speech ]]; then
    # Only synthesized audio and the bundled models are used, with an empty cache.
    script="The first light reaches the mountain. Below the ridge a river winds through the valley."
    say -v Samantha -o .build/tiny-us.aiff "$script"
    say -v Rishi -o .build/tiny-in.aiff "$script"
    afconvert -f WAVE -d LEI16@48000 -c 2 .build/tiny-in.aiff .build/tiny-in.wav
    .build/tinyasr-tests "$script" .build/tiny-us.aiff .build/tiny-in.wav
else
    .build/tinyasr-tests
fi
