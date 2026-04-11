#!/usr/bin/swift

// Required parameters:
// @raycast.schemaVersion 1
// @raycast.title clean-folder
// @raycast.mode fullOutput

// Optional parameters:
// @raycast.icon 🧹
// @raycast.packageName Tools
// @raycast.argument1 { "type": "text", "placeholder": "Folder path or name (e.g. ~/Downloads/temp)" }

// Documentation:
// @raycast.description Moves all items inside the given folder to Trash and shows statistics
// @raycast.author Andrey Matveev

import Foundation
import AppKit

let fileManager = FileManager.default

func formatBytes(_ bytes: Int64) -> String {
    let formatter = ByteCountFormatter()
    formatter.allowedUnits = [.useBytes, .useKB, .useMB, .useGB]
    formatter.countStyle = .file
    return formatter.string(fromByteCount: bytes)
}

func getFileSize(_ url: URL) -> Int64 {
    do {
        let attributes = try fileManager.attributesOfItem(atPath: url.path)
        return attributes[.size] as? Int64 ?? 0
    } catch {
        return 0
    }
}

func getFolderSize(_ url: URL) -> Int64 {
    var totalSize: Int64 = 0
    if let enumerator = fileManager.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) {
        for case let fileURL as URL in enumerator {
            totalSize += getFileSize(fileURL)
        }
    }
    return totalSize
}

func resolveTargetFolder(raw: String) -> URL? {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }

    let expanded = (trimmed as NSString).expandingTildeInPath
    var candidates: [URL] = []

    if (expanded as NSString).isAbsolutePath {
        candidates.append(URL(fileURLWithPath: expanded, isDirectory: true))
    } else {
        let cwd = URL(fileURLWithPath: fileManager.currentDirectoryPath, isDirectory: true)
        candidates.append(cwd.appendingPathComponent(trimmed, isDirectory: true))
        let desktopChild = fileManager.homeDirectoryForCurrentUser
            .appendingPathComponent("Desktop", isDirectory: true)
            .appendingPathComponent(trimmed, isDirectory: true)
        candidates.append(desktopChild)
    }

    for url in candidates {
        var isDir: ObjCBool = false
        guard fileManager.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else { continue }
        return url
    }
    return nil
}

guard CommandLine.arguments.count > 1 else {
    print("❌ Usage: clean-folder <folder>")
    print("   Pass a folder path (absolute, ~/…, or relative to cwd) or a folder name on Desktop.")
    exit(1)
}

let rawArg = CommandLine.arguments[1]
guard let targetFolder = resolveTargetFolder(raw: rawArg) else {
    print("❌ Not a folder or not found: \(rawArg)")
    exit(1)
}

do {
    let contents = try fileManager.contentsOfDirectory(
        at: targetFolder,
        includingPropertiesForKeys: [.isDirectoryKey],
        options: [.skipsHiddenFiles]
    )
    
    if contents.isEmpty {
        print("✨ Folder is already empty: \(targetFolder.path)")
        exit(0)
    }
    
    var filesRemoved = 0
    var foldersRemoved = 0
    var totalBytes: Int64 = 0
    var errors = 0
    
    print("🧹 Cleaning: \(targetFolder.path)")
    print("━━━━━━━━━━━━━━━━━━━━━━━━━━━━")
    
    for item in contents {
        let isDirectory = (try? item.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false
        
        // Calculate size
        if isDirectory {
            totalBytes += getFolderSize(item)
        } else {
            totalBytes += getFileSize(item)
        }
        
        // Move to trash
        do {
            try fileManager.trashItem(at: item, resultingItemURL: nil)
            if isDirectory {
                foldersRemoved += 1
            } else {
                filesRemoved += 1
            }
        } catch {
            errors += 1
            print("❌ Failed: \(item.lastPathComponent)")
        }
    }
    
    print("")
    print("📊 Statistics:")
    print("━━━━━━━━━━━━━━━━━━━━━━━━━━━━")
    print("📄 Files removed:   \(filesRemoved)")
    print("📁 Folders removed: \(foldersRemoved)")
    print("💾 Space freed:     \(formatBytes(totalBytes))")
    
    if errors > 0 {
        print("⚠️  Errors:         \(errors)")
    }
    
    print("")
    print("✅ Done! Items moved to Trash.")
    
} catch {
    print("❌ Error: \(error.localizedDescription)")
}
