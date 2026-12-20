#!/bin/sh
# Compiles the text pipeline for macOS with a stand-in for UITextDocumentProxy and runs the tests.
set -e
cd "$(dirname "$0")/.."
tmp="${TMPDIR:-/tmp}/vck-tests"; mkdir -p "$tmp"
{ echo 'import Foundation'
  echo 'protocol UITextDocumentProxy: AnyObject { var documentIdentifier: UUID { get }; var documentContextAfterInput: String? { get }; var selectedText: String? { get }; var documentContextBeforeInput: String? { get }; func deleteBackward(); func insertText(_ s: String) }'
  sed '/^import UIKit/d' Keyboard/TextPipeline.swift; sed '/^import Foundation/d' Shared/Vocabulary.swift Shared/AppGroup.swift; } > "$tmp/pipeline.swift"
cp Tests/pipeline_tests.swift "$tmp/main.swift"
swiftc -swift-version 6 -o "$tmp/tests" "$tmp/pipeline.swift" "$tmp/main.swift"
"$tmp/tests"
# Exercise the real polling client and atomic messages in an isolated directory.
voice="$(mktemp -d)"
trap 'rm -rf "$voice"' EXIT
sed '/private static func url/,/^    }/c\
    private static func url(_ name: String) -> URL? { URL(fileURLWithPath: name) }
' Shared/VoiceLink.swift > "$voice/VoiceLink.swift"
swiftc -swift-version 6 -o "$voice/tests" "$voice/VoiceLink.swift" Keyboard/VoiceClient.swift App/VoiceSession.swift Shared/AppGroup.swift Tests/voice_tests.swift
(cd "$voice" && ./tests)
