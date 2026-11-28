#!/usr/bin/swift

// Required parameters:
// @raycast.schemaVersion 1
// @raycast.title open-loop-url
// @raycast.mode compact

// Optional parameters:
// @raycast.icon 🔗
// @raycast.packageName Tools
// @raycast.argument1 { "type": "text", "placeholder": "URL (https://...) or leave it empty for clipboard", "optional": true}

// Documentation:
// @raycast.description Converts http/https URL to loop:// and opens it. Uses clipboard if no argument provided.
// @raycast.author Your Name

import Foundation
import AppKit

// Get input from argument or clipboard
var input: String = ""

if CommandLine.arguments.count > 1 && !CommandLine.arguments[1].isEmpty {
    // Use argument
    input = CommandLine.arguments[1]
} else {
    // Use clipboard
    guard let clipboardContent = NSPasteboard.general.string(forType: .string) else {
        print("❌ No URL in clipboard")
        exit(1)
    }
    input = clipboardContent.trimmingCharacters(in: .whitespacesAndNewlines)
}

// Validate URL
guard let url = URL(string: input) else {
    print("❌ Invalid URL format: \(input)")
    exit(1)
}

// Check if scheme is http or https
guard let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme) else {
    print("❌ URL must start with http:// or https://")
    exit(1)
}

// Build new URL with loop:// scheme
var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
components?.scheme = "loop"

guard let loopURL = components?.url else {
    print("❌ Failed to create loop URL")
    exit(1)
}

// Open URL
NSWorkspace.shared.open(loopURL)

print("✅ Opened: \(loopURL.absoluteString)")
