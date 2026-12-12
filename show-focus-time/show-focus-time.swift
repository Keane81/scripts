#!/usr/bin/swift

// Required parameters:
// @raycast.schemaVersion 1
// @raycast.title focus-time
// @raycast.mode fullOutput

// Optional parameters:
// @raycast.icon 🎯
// @raycast.packageName Tools
// @raycast.argument1 { "type": "text", "placeholder": "days (default 7)", "optional": true }

// Documentation:
// @raycast.description Shows time spent in Focus mode per day
// @raycast.author Andrey Matveev

import Foundation

// Log lines are written by a Shortcuts automation: <unix time>,<on|off>[,<mode name>]
// The log lies in the "logs" folder next to the script.
let logPath = ProcessInfo.processInfo.environment["FOCUS_LOG"]
    ?? URL(fileURLWithPath: #filePath).resolvingSymlinksInPath()
        .deletingLastPathComponent().appendingPathComponent("logs/focus-log.csv").path
// The automation writes both lines of a session at once: "on", then "off" with the planned end.

func fail(_ message: String) -> Never {
    print("❌ \(message)")
    exit(1)
}

var dayCount = 7
let argument = CommandLine.arguments.dropFirst().first?.trimmingCharacters(in: .whitespaces) ?? ""
if !argument.isEmpty {
    guard let value = Int(argument), (1...366).contains(value) else {
        fail("The number of days must be from 1 to 366")
    }
    dayCount = value
}

guard let text = try? String(contentsOfFile: logPath, encoding: .utf8) else {
    fail("Cannot read \(logPath). Set up the Shortcuts automations first (see README.md)")
}

let calendar = Calendar.current
let now = Date()

func formatter(_ format: String) -> DateFormatter {
    let result = DateFormatter()
    result.locale = Locale(identifier: "en_US_POSIX")
    result.dateFormat = format
    return result
}
let dayFormatter = formatter("EEE dd.MM")
let timeFormatter = formatter("HH:mm")
let weekdayFormatter = formatter("EEE")
let dateFormatter = formatter("dd.MM")

func formatDuration(_ seconds: TimeInterval) -> String {
    let minutes = Int(seconds) / 60
    return String(format: "%dh %02dm", minutes / 60, minutes % 60)
}

// MARK: - Parsing

// A session is an "on" line followed by an "off" line of the same mode.
var sessions: [(start: Date, end: Date, isRunning: Bool)] = []
var pending: (date: Date, mode: String)?
var badLines = 0
for line in text.components(separatedBy: .newlines) {
    if line.trimmingCharacters(in: .whitespaces).isEmpty { continue }
    let parts = line.split(separator: ",", maxSplits: 2, omittingEmptySubsequences: false).map {
        $0.trimmingCharacters(in: .whitespaces)
    }
    guard parts.count >= 2, let stamp = TimeInterval(parts[0]), ["on", "off"].contains(parts[1]) else {
        badLines += 1
        continue
    }
    let date = Date(timeIntervalSince1970: stamp)
    let mode = parts.count > 2 ? parts[2] : ""
    if parts[1] == "on" {
        if pending != nil { badLines += 1 }
        pending = (date, mode)
    } else if let start = pending, start.mode == mode, date >= start.date {
        // The end of a running session is in the future.
        if start.date <= now { sessions.append((start.date, min(date, now), date > now)) }
        pending = nil
    } else {
        badLines += 1
    }
}
if pending != nil { badLines += 1 }

// MARK: - Output

// The part of a session that falls inside the interval. Sessions over midnight are split.
func overlap(_ start: Date, _ end: Date, _ interval: DateInterval) -> TimeInterval {
    max(0, min(end, interval.end).timeIntervalSince(max(start, interval.start)))
}

// Vertical bars, one column per day, the oldest day on the left. All bars share one scale:
// the busiest day has the full height. Long periods are split into rows of a week.
func printChart(days: [DateInterval], times: [TimeInterval]) {
    let height = 8
    let steps = ["▁", "▂", "▃", "▄", "▅", "▆", "▇", "█"]
    let longest = times.max() ?? 0
    guard longest > 0 else { return }
    // The height of each bar in eighths of a line. Any non-zero time stays visible.
    let units = times.map { $0 > 0 ? max(1, Int(($0 / longest * Double(height * 8)).rounded())) : 0 }

    func cell(_ text: String) -> String {
        String(repeating: " ", count: max(0, 6 - text.count) / 2)
            + text.padding(toLength: 6 - max(0, 6 - text.count) / 2, withPad: " ", startingAt: 0)
    }
    func printRow(_ cells: [String]) {
        print(cells.map(cell).joined(separator: " "))
    }

    print("\n📊 Chart (h:mm)")
    print("━━━━━━━━━━━━━━━━━━━━━━")
    // Rows of seven days are filled from the newest day, so only the first row can be shorter.
    var first = 0
    var last = days.count % 7 == 0 ? 7 : days.count % 7
    while first < days.count {
        let range = first..<last
        printRow(range.map { index in
            let minutes = Int(times[index]) / 60
            return String(format: "%d:%02d", minutes / 60, minutes % 60)
        })
        for level in stride(from: height - 1, through: 0, by: -1) {
            printRow(range.map { index in
                let fill = min(8, units[index] - level * 8)
                return fill > 0 ? String(repeating: steps[fill - 1], count: 4) : ""
            })
        }
        printRow(range.map { _ in "──────" })
        printRow(range.map { weekdayFormatter.string(from: days[$0].start) })
        printRow(range.map { dateFormatter.string(from: days[$0].start) })
        print("")
        first = last
        last += 7
    }
}

let today = calendar.dateInterval(of: .day, for: now)!
let days = (0..<dayCount).map { offset in
    calendar.dateInterval(of: .day, for: calendar.date(byAdding: .day, value: -offset, to: today.start)!)!
}

print("🎯 Focus today: \(formatDuration(sessions.reduce(0) { $0 + overlap($1.start, $1.end, today) }))")
print("━━━━━━━━━━━━━━━━━━━━━━")
for session in sessions where overlap(session.start, session.end, today) > 0 {
    let start = max(session.start, today.start)
    let end = session.isRunning ? "now" : timeFormatter.string(from: session.end)
    let marker = session.isRunning ? "🔴" : "✅"
    print("\(marker) \(timeFormatter.string(from: start))–\(end)  \(formatDuration(overlap(session.start, session.end, today)))")
}

if dayCount > 1 {
    print("\n📅 Last \(dayCount) days")
    print("━━━━━━━━━━━━━━━━━━━━━━")
    let times = days.map { day in sessions.reduce(0) { $0 + overlap($1.start, $1.end, day) } }
    for (day, time) in zip(days, times) {
        print("\(dayFormatter.string(from: day.start))  \(formatDuration(time))")
    }
    print("Σ Total: \(formatDuration(times.reduce(0, +)))")
    printChart(days: days.reversed(), times: times.reversed())
}

if badLines > 0 { print("\n⚠️ Skipped unreadable or unpaired log lines: \(badLines)") }
