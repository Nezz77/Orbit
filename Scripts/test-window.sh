#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
swiftc -parse-as-library -target "$(uname -m)-apple-macosx26.0" -module-cache-path .build/modules \
    Sources/Workspace/WorkspaceWindowControls.swift Tests/Workspace/WindowControlTests.swift \
    -o .build/window-tests
.build/window-tests
