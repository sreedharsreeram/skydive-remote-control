#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build
swiftc -parse-as-library Mac/Sources/Remote/{VoiceListener,VoiceOutput,MacInput}.swift scripts/test-listener.swift -o .build/test-listener
.build/test-listener
