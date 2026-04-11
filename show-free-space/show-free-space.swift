#!/usr/bin/swift

// Required parameters:
// @raycast.schemaVersion 1
// @raycast.title show-free-space
// @raycast.mode fullOutput

// Optional parameters:
// @raycast.icon 💾
// @raycast.packageName Tools

// Documentation:
// @raycast.description Script to show free space on hard disk
// @raycast.author Andrey Matveev

import Foundation

func formatBytes(_ bytes: Int64) -> String {
    let formatter = ByteCountFormatter()
    formatter.allowedUnits = [.useGB, .useTB]
    formatter.countStyle = .file
    return formatter.string(fromByteCount: bytes)
}

do {
    let fileURL = URL(fileURLWithPath: "/")
    let values = try fileURL.resourceValues(forKeys: [
        .volumeAvailableCapacityForImportantUsageKey,
        .volumeTotalCapacityKey,
        .volumeNameKey
    ])
    
    let name = values.volumeName ?? "Macintosh HD"
    let free = values.volumeAvailableCapacityForImportantUsage ?? 0
    let total = Int64(values.volumeTotalCapacity ?? 0)
    let used = total - free
    let freePercent = Double(free) / Double(total) * 100
    let usedPercent = Double(used) / Double(total) * 100
    
    print("📁 Volume: \(name)")
    print("━━━━━━━━━━━━━━━━━━━━━━")
    print("💾 Total:  \(formatBytes(total))")
    print("📦 Used:   \(formatBytes(used)) (\(String(format: "%.1f", usedPercent))%)")
    print("✅ Free:   \(formatBytes(free)) (\(String(format: "%.1f", freePercent))%)")
} catch {
    print("❌ Error: \(error.localizedDescription)")
}
