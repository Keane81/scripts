#!/usr/bin/swift

// Required parameters:
// @raycast.schemaVersion 1
// @raycast.title my-day
// @raycast.mode fullOutput

// Optional parameters:
// @raycast.icon 📅
// @raycast.packageName Tools

// Documentation:
// @raycast.description Shows today's events from Outlook or an ICS calendar
// @raycast.author Andrey Matveev

import Foundation

let configName = "show-today-events.config"
let ewsKeychainService = "show-today-events EWS"
let configPath = URL(fileURLWithPath: #filePath).resolvingSymlinksInPath()
    .deletingLastPathComponent().appendingPathComponent(configName).path

func fail(_ message: String) -> Never {
    print("❌ \(message)")
    exit(1)
}

var warnings = Set<String>()

// MARK: - Loading

func readSettings() -> [String: String] {
    let text = (try? String(contentsOfFile: configPath, encoding: .utf8)) ?? ""
    var settings: [String: String] = [:]
    for line in text.components(separatedBy: .newlines) {
        // Split at the first "=" only: the link may contain more of them.
        let pair = line.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map {
            $0.trimmingCharacters(in: .whitespaces)
        }
        guard pair.count == 2, settings[pair[0]] == nil else { continue }
        let value = pair[1].trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        if !value.isEmpty { settings[pair[0]] = value }
    }
    return settings
}

func download(_ source: String) -> Data {
    // A local file path is accepted too.
    if source.hasPrefix("/") || source.hasPrefix("~") {
        let path = (source as NSString).expandingTildeInPath
        guard let data = FileManager.default.contents(atPath: path) else { fail("Cannot read the calendar file") }
        return data
    }

    var address = source
    if address.lowercased().hasPrefix("webcal://") {
        address = "https://" + address.dropFirst("webcal://".count)
    }
    guard let url = URL(string: address), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
        fail("The calendar link is not a valid URL")
    }

    var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
    request.setValue("text/calendar", forHTTPHeaderField: "Accept")

    // The server may fail from time to time, so a 5xx answer is retried.
    let attempts = 3
    var problem = "Unknown error"
    for attempt in 1...attempts {
        var result: Data?
        var serverError = false
        let semaphore = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: request) { data, response, error in
            if let error = error {
                problem = error.localizedDescription
            } else if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                problem = "HTTP \(http.statusCode)"
                serverError = http.statusCode >= 500
            } else {
                result = data
            }
            semaphore.signal()
        }.resume()
        semaphore.wait()

        if let data = result { return data }
        if !serverError || attempt == attempts { break }
        Thread.sleep(forTimeInterval: 1)
    }
    fail("Download failed: \(problem)")
}

// MARK: - Parsing

struct Property {
    let name: String
    let params: [String: String]
    let value: String
}

/// Joins folded lines on raw bytes: some servers split a line in the middle of a UTF-8 character.
func unfold(_ data: Data) -> [String] {
    let bytes = [UInt8](data)
    var output: [UInt8] = []
    output.reserveCapacity(bytes.count)
    var i = 0
    while i < bytes.count {
        if bytes[i] == 13 { i += 1; continue }
        if bytes[i] == 10, i + 1 < bytes.count, bytes[i + 1] == 32 || bytes[i + 1] == 9 {
            i += 2
            continue
        }
        output.append(bytes[i])
        i += 1
    }
    return String(decoding: output, as: UTF8.self).split(separator: "\n").map(String.init)
}

func parseLine(_ line: String) -> Property? {
    var inQuotes = false
    var parts: [String] = []
    var current = ""
    var index = line.startIndex
    while index < line.endIndex {
        let c = line[index]
        if c == "\"" {
            inQuotes.toggle()
        } else if c == ";" && !inQuotes {
            parts.append(current)
            current = ""
        } else if c == ":" && !inQuotes {
            parts.append(current)
            var params: [String: String] = [:]
            for part in parts.dropFirst() {
                let pair = part.split(separator: "=", maxSplits: 1).map(String.init)
                if pair.count == 2 { params[pair[0].uppercased()] = pair[1] }
            }
            return Property(name: parts[0].uppercased(), params: params,
                            value: String(line[line.index(after: index)...]))
        } else {
            current.append(c)
        }
        index = line.index(after: index)
    }
    return nil
}

/// Returns properties of every VEVENT, ignoring nested components such as VALARM.
func parseEvents(_ lines: [String]) -> [[Property]] {
    var events: [[Property]] = []
    var stack: [String] = []
    var current: [Property] = []
    for line in lines {
        guard let property = parseLine(line) else { continue }
        if property.name == "BEGIN" {
            stack.append(property.value.uppercased())
            if stack.last == "VEVENT" { current = [] }
        } else if property.name == "END" {
            if stack.last == "VEVENT" { events.append(current) }
            _ = stack.popLast()
        } else if stack.last == "VEVENT" {
            current.append(property)
        }
    }
    return events
}

func unescapeText(_ text: String) -> String {
    var result = ""
    var escaped = false
    for c in text {
        if escaped {
            result.append(c == "n" || c == "N" ? " " : c)
            escaped = false
        } else if c == "\\" {
            escaped = true
        } else {
            result.append(c)
        }
    }
    return result.trimmingCharacters(in: .whitespacesAndNewlines)
}

// MARK: - Dates

// Outlook and Exchange often use Windows time zone names.
let windowsZones: [String: String] = [
    "Russian Standard Time": "Europe/Moscow",
    "Russia Time Zone 3": "Europe/Samara",
    "Kaliningrad Standard Time": "Europe/Kaliningrad",
    "Ekaterinburg Standard Time": "Asia/Yekaterinburg",
    "Omsk Standard Time": "Asia/Omsk",
    "N. Central Asia Standard Time": "Asia/Novosibirsk",
    "North Asia Standard Time": "Asia/Krasnoyarsk",
    "North Asia East Standard Time": "Asia/Irkutsk",
    "Yakutsk Standard Time": "Asia/Yakutsk",
    "Vladivostok Standard Time": "Asia/Vladivostok",
    "Belarus Standard Time": "Europe/Minsk",
    "FLE Standard Time": "Europe/Kiev",
    "GTB Standard Time": "Europe/Bucharest",
    "W. Europe Standard Time": "Europe/Berlin",
    "Central Europe Standard Time": "Europe/Budapest",
    "Central European Standard Time": "Europe/Warsaw",
    "Romance Standard Time": "Europe/Paris",
    "GMT Standard Time": "Europe/London",
    "Turkey Standard Time": "Europe/Istanbul",
    "Georgian Standard Time": "Asia/Tbilisi",
    "Caucasus Standard Time": "Asia/Yerevan",
    "Arabian Standard Time": "Asia/Dubai",
    "West Asia Standard Time": "Asia/Tashkent",
    "Central Asia Standard Time": "Asia/Almaty",
    "India Standard Time": "Asia/Kolkata",
    "China Standard Time": "Asia/Shanghai",
    "Tokyo Standard Time": "Asia/Tokyo",
    "Eastern Standard Time": "America/New_York",
    "Central Standard Time": "America/Chicago",
    "Mountain Standard Time": "America/Denver",
    "Pacific Standard Time": "America/Los_Angeles",
    "UTC": "UTC"
]

func timeZone(for id: String?) -> TimeZone {
    guard let raw = id?.trimmingCharacters(in: CharacterSet(charactersIn: "\"")) else { return .current }
    // An unknown zone is read as local time.
    return TimeZone(identifier: windowsZones[raw] ?? raw) ?? .current
}

func calendar(_ zone: TimeZone, weekStart: Int = 2) -> Calendar {
    var result = Calendar(identifier: .gregorian)
    result.timeZone = zone
    result.firstWeekday = weekStart
    return result
}

struct ICSDate {
    let date: Date
    let allDay: Bool
    let zone: TimeZone
}

func parseDate(_ value: String, tzid: String?) -> ICSDate? {
    let allDay = !value.contains("T")
    let zone: TimeZone
    if allDay {
        zone = .current
    } else if value.hasSuffix("Z") {
        zone = TimeZone(identifier: "UTC")!
    } else {
        zone = timeZone(for: tzid)
    }
    let digits = value.filter { $0.isNumber }.map { String($0) }.joined()
    guard digits.count >= (allDay ? 8 : 14) else { return nil }
    func number(_ from: Int, _ length: Int) -> Int {
        Int(digits.dropFirst(from).prefix(length)) ?? 0
    }
    var parts = DateComponents()
    parts.year = number(0, 4)
    parts.month = number(4, 2)
    parts.day = number(6, 2)
    if !allDay {
        parts.hour = number(8, 2)
        parts.minute = number(10, 2)
        parts.second = number(12, 2)
    }
    guard let date = calendar(zone).date(from: parts) else { return nil }
    return ICSDate(date: date, allDay: allDay, zone: zone)
}

func parseDuration(_ value: String) -> TimeInterval {
    let units: [Character: Double] = ["W": 604800, "D": 86400, "H": 3600, "M": 60, "S": 1]
    var total = 0.0
    var number = ""
    for c in value {
        if c.isNumber {
            number.append(c)
        } else if let unit = units[c] {
            total += (Double(number) ?? 0) * unit
            number = ""
        }
    }
    return value.hasPrefix("-") ? -total : total
}

// MARK: - Recurrence

let weekdayNumbers = ["SU": 1, "MO": 2, "TU": 3, "WE": 4, "TH": 5, "FR": 6, "SA": 7]

struct Rule {
    let frequency: String
    let interval: Int
    let count: Int?
    let until: ICSDate?
    let weekStart: Int
    let byDay: [(ordinal: Int?, weekday: Int)]
    let byMonthDay: [Int]
    let byMonth: [Int]
    let bySetPos: [Int]

    init?(_ text: String, start: ICSDate) {
        var fields: [String: String] = [:]
        for part in text.split(separator: ";") {
            let pair = part.split(separator: "=", maxSplits: 1).map(String.init)
            if pair.count == 2 { fields[pair[0].uppercased()] = pair[1].uppercased() }
        }
        guard let frequency = fields["FREQ"], ["DAILY", "WEEKLY", "MONTHLY", "YEARLY"].contains(frequency) else {
            return nil
        }
        if ["BYWEEKNO", "BYYEARDAY", "BYHOUR", "BYMINUTE", "BYSECOND"].contains(where: { fields[$0] != nil }) {
            return nil
        }
        func numbers(_ key: String) -> [Int] {
            (fields[key] ?? "").split(separator: ",").compactMap { Int($0) }
        }
        self.frequency = frequency
        interval = max(Int(fields["INTERVAL"] ?? "") ?? 1, 1)
        count = Int(fields["COUNT"] ?? "")
        until = fields["UNTIL"].flatMap { parseDate($0, tzid: start.zone.identifier) }
        weekStart = weekdayNumbers[fields["WKST"] ?? "MO"] ?? 2
        byDay = (fields["BYDAY"] ?? "").split(separator: ",").compactMap { item in
            guard let weekday = weekdayNumbers[String(item.suffix(2))] else { return nil }
            return (Int(item.dropLast(2)), weekday)
        }
        byMonthDay = numbers("BYMONTHDAY")
        byMonth = numbers("BYMONTH")
        bySetPos = numbers("BYSETPOS")
        // "20th Monday of the year" is not supported.
        if frequency == "YEARLY" && byMonth.isEmpty && byDay.contains(where: { $0.ordinal != nil }) { return nil }
    }

    /// Whether the day satisfies the rule, not counting INTERVAL and BYSETPOS.
    private func fits(_ day: Date, start: Date, cal: Calendar) -> Bool {
        let d = cal.dateComponents([.year, .month, .day, .weekday], from: day)
        let s = cal.dateComponents([.month, .day, .weekday], from: start)
        if !byMonth.isEmpty && !byMonth.contains(d.month!) { return false }

        if !byMonthDay.isEmpty {
            let length = cal.range(of: .day, in: .month, for: day)!.count
            if !byMonthDay.contains(d.day!) && !byMonthDay.contains(d.day! - length - 1) { return false }
        }
        if !byDay.isEmpty {
            let length = cal.range(of: .day, in: .month, for: day)!.count
            let fromStart = (d.day! - 1) / 7 + 1
            let fromEnd = -((length - d.day!) / 7 + 1)
            let found = byDay.contains { item in
                item.weekday == d.weekday! &&
                    (item.ordinal == nil || item.ordinal == fromStart || item.ordinal == fromEnd)
            }
            if !found { return false }
        }

        let noDayRule = byDay.isEmpty && byMonthDay.isEmpty
        switch frequency {
        case "WEEKLY":
            return !byDay.isEmpty || d.weekday == s.weekday
        case "MONTHLY":
            return !noDayRule || d.day == s.day
        case "YEARLY":
            if byMonth.isEmpty && byDay.isEmpty && d.month != s.month { return false }
            return !noDayRule || d.day == s.day
        default:
            return true
        }
    }

    func matches(_ day: Date, start: Date, cal: Calendar) -> Bool {
        let unit: Calendar.Component
        switch frequency {
        case "DAILY": unit = .day
        case "WEEKLY": unit = .weekOfYear
        case "MONTHLY": unit = .month
        default: unit = .year
        }
        guard let period = cal.dateInterval(of: unit, for: day),
              let first = cal.dateInterval(of: unit, for: start) else { return false }
        // Noon keeps the difference exact across DST changes.
        let difference = cal.dateComponents([unit == .weekOfYear ? .day : unit],
                                            from: first.start.addingTimeInterval(43200),
                                            to: period.start.addingTimeInterval(43200))
        let steps: Int
        switch unit {
        case .day: steps = difference.day!
        case .weekOfYear: steps = difference.day! / 7
        case .month: steps = difference.month!
        default: steps = difference.year!
        }
        if steps % interval != 0 || !fits(day, start: start, cal: cal) { return false }
        if bySetPos.isEmpty { return true }

        var candidates: [Date] = []
        var cursor = period.start
        while cursor < period.end {
            if fits(cursor, start: start, cal: cal) { candidates.append(cursor) }
            cursor = cal.date(byAdding: .day, value: 1, to: cursor)!
        }
        guard let index = candidates.firstIndex(where: { cal.isDate($0, inSameDayAs: day) }) else { return false }
        return bySetPos.contains(index + 1) || bySetPos.contains(index - candidates.count)
    }

    /// Start times of occurrences earlier than `limit`.
    func occurrences(from start: ICSDate, before limit: Date) -> [Date] {
        let cal = calendar(start.zone, weekStart: weekStart)
        let time = cal.dateComponents([.hour, .minute, .second], from: start.date)
        let firstDay = cal.startOfDay(for: start.date)
        var result: [Date] = []
        var offset = 0
        while count.map({ result.count < $0 }) ?? true {
            // Noon avoids days whose midnight does not exist.
            let noon = cal.date(byAdding: .day, value: offset,
                                to: cal.date(bySettingHour: 12, minute: 0, second: 0, of: firstDay)!)!
            offset += 1
            var parts = cal.dateComponents([.year, .month, .day], from: noon)
            parts.hour = time.hour
            parts.minute = time.minute
            parts.second = time.second
            let moment = cal.date(from: parts)!
            if moment >= limit { break }
            // DTSTART is always the first occurrence.
            if offset > 1 && !matches(noon, start: start.date, cal: cal) { continue }
            if let until = until {
                if until.allDay {
                    let lastDay = Calendar.current.dateComponents([.year, .month, .day], from: until.date)
                    let end = cal.date(byAdding: .day, value: 1, to: cal.date(from: lastDay)!)!
                    if moment >= end { break }
                } else if moment > until.date {
                    break
                }
            }
            result.append(moment)
        }
        return result
    }
}

// MARK: - Meeting links

/// Web links found in a text, including ones written without "https://".
func webLinks(_ text: String) -> [URL] {
    guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return [] }
    return detector.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
        guard let url = match.url, let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let range = Range(match.range, in: text) else { return nil }
        return text[range].contains("://") ? url : URL(string: "https://" + text[range])
    }
}

/// Whether the link leads to a KTalk room or a Zoom meeting, not to a help page or a recording.
func isCallLink(_ url: URL) -> Bool {
    let host = url.host?.lowercased() ?? ""
    let path = url.path.lowercased()
    func belongs(to domain: String) -> Bool {
        host == domain || host.hasSuffix("." + domain)
    }
    if belongs(to: "ktalk.ru") {
        return path.count > 1 && !path.hasPrefix("/recordings")
    }
    if belongs(to: "zoom.us") || belongs(to: "zoom.com") {
        return ["/j/", "/my/", "/w/", "/wc/", "/s/", "/meeting/register", "/webinar/register"]
            .contains { path.hasPrefix($0) }
    }
    return false
}

/// Standard fields come first; the description is searched only if they have no link.
func meetingLink(_ event: [Property], location: String) -> String? {
    func values(_ names: [String]) -> String {
        event.filter { names.contains($0.name) }.map { unescapeText($0.value) }.joined(separator: " ")
    }
    let conference = webLinks(values(["CONFERENCE", "X-GOOGLE-CONFERENCE", "X-MICROSOFT-SKYPETEAMSMEETINGURL"]))
    let place = webLinks(location)
    // The URL field may point to the event page, so a call from the description wins over it.
    let page = webLinks(values(["URL"]))
    let link = conference.first
        ?? place.first
        ?? page.first(where: isCallLink)
        ?? webLinks(values(["DESCRIPTION"])).first(where: isCallLink)
        ?? page.first
    return link?.absoluteString
}

// MARK: - Events

struct Occurrence {
    let title: String
    let location: String
    let link: String?
    let start: Date
    let end: Date
    let allDay: Bool
}

// MARK: - Exchange Web Services

struct EWSError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

func commandOutput(_ path: String, _ arguments: [String], input: Data? = nil) throws -> (Data, Int32) {
    let process = Process()
    let output = Pipe()
    let inputPipe = Pipe()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    process.standardInput = input == nil ? FileHandle.nullDevice : inputPipe
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    try process.run()
    if let input = input {
        let writer = inputPipe.fileHandleForWriting
        defer { try? writer.close() }
        try writer.write(contentsOf: input)
    }
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return (data, process.terminationStatus)
}

struct ExchangeCalendar {
    let endpoint: URL
    let credentials: String

    init(url: String, user: String) throws {
        guard let endpoint = URL(string: url), endpoint.scheme == "https",
              endpoint.host != nil, endpoint.user == nil, endpoint.password == nil else {
            throw EWSError(message: "EWS_URL must be an HTTPS URL without credentials")
        }
        let (data, status) = try commandOutput("/usr/bin/security", [
            "find-generic-password", "-s", ewsKeychainService, "-a", user, "-w"
        ])
        guard status == 0, var password = String(data: data, encoding: .utf8) else {
            throw EWSError(message: "Cannot read the EWS password from Keychain (\(ewsKeychainService))")
        }
        if password.hasSuffix("\n") { password.removeLast() }
        guard !password.isEmpty else { throw EWSError(message: "The EWS password in Keychain is empty") }
        self.endpoint = endpoint
        self.credentials = "\(user):\(password)"
    }

    private func request(_ body: String) throws -> XMLDocument {
        // Send both the credentials and the SOAP body through stdin, out of the process arguments.
        func curlValue(_ value: String) -> String {
            "\"" + value.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
                .replacingOccurrences(of: "\r", with: "\\r")
                .replacingOccurrences(of: "\n", with: "\\n")
                .replacingOccurrences(of: "\t", with: "\\t") + "\""
        }
        let envelope = """
        <s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"
                    xmlns:m="http://schemas.microsoft.com/exchange/services/2006/messages"
                    xmlns:t="http://schemas.microsoft.com/exchange/services/2006/types">
          <s:Header><t:RequestServerVersion Version="Exchange2016"/></s:Header>
          <s:Body>\(body)</s:Body>
        </s:Envelope>
        """
        let config = "user = \(curlValue(credentials))\ndata-binary = \(curlValue(envelope))\n"
        let (data, status) = try commandOutput("/usr/bin/curl", [
            "-q", "--silent", "--max-time", "25", "--http1.1", "--ntlm",
            "--header", "Content-Type: text/xml; charset=utf-8", "--write-out", "\n%{http_code}",
            "--url", endpoint.absoluteString, "--config", "-"
        ], input: Data(config.utf8))
        guard status == 0, let separator = data.lastIndex(of: 10) else {
            throw EWSError(message: "EWS connection failed (curl \(status))")
        }
        let http = String(decoding: data.dropFirst(separator + 1), as: UTF8.self)
        guard http == "200" else { throw EWSError(message: "EWS returned HTTP \(http)") }
        return try XMLDocument(data: Data(data[..<separator]), options: [.nodeLoadExternalEntitiesNever])
    }

    func occurrences(dayStart: Date, dayEnd: Date) throws -> [Occurrence] {
        let dates = ISO8601DateFormatter()
        let fractionalDates = ISO8601DateFormatter()
        fractionalDates.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let response = try request("""
        <m:FindItem Traversal="Shallow">
          <m:ItemShape><t:BaseShape>IdOnly</t:BaseShape><t:AdditionalProperties>
            <t:FieldURI FieldURI="item:Subject"/>
            <t:FieldURI FieldURI="calendar:Start"/>
            <t:FieldURI FieldURI="calendar:End"/>
            <t:FieldURI FieldURI="calendar:Location"/>
            <t:FieldURI FieldURI="calendar:IsAllDayEvent"/>
            <t:FieldURI FieldURI="calendar:IsCancelled"/>
          </t:AdditionalProperties></m:ItemShape>
          <m:CalendarView MaxEntriesReturned="1000" StartDate="\(dates.string(from: dayStart))"
                          EndDate="\(dates.string(from: dayEnd))"/>
          <m:ParentFolderIds><t:DistinguishedFolderId Id="calendar"/></m:ParentFolderIds>
        </m:FindItem>
        """)
        let code = try response.nodes(forXPath: "//*[local-name()='ResponseCode']").first?.stringValue
        guard code == "NoError",
              let folder = try response.nodes(forXPath: "//*[local-name()='RootFolder']").first as? XMLElement else {
            throw EWSError(message: "EWS could not read the calendar (\(code ?? "invalid response"))")
        }
        guard folder.attribute(forName: "IncludesLastItemInRange")?.stringValue == "true" else {
            throw EWSError(message: "EWS returned an incomplete calendar view")
        }
        let items = try folder.nodes(forXPath: "./*[local-name()='Items']/*[local-name()='CalendarItem']")
            .compactMap { $0 as? XMLElement }
        let appointments = items.filter { value("IsCancelled", in: $0) != "true" }
        let needBody = appointments.filter { webLinks(value("Location", in: $0)).isEmpty }
        var bodies: [String: String] = [:]
        do {
            bodies = try descriptions(for: needBody)
        } catch {
            warnings.insert("EWS meeting descriptions could not be loaded")
        }
        return appointments.compactMap { item in
            let rawStart = value("Start", in: item)
            let rawEnd = value("End", in: item)
            guard let start = dates.date(from: rawStart) ?? fractionalDates.date(from: rawStart),
                  let end = dates.date(from: rawEnd) ?? fractionalDates.date(from: rawEnd),
                  start < dayEnd, end > dayStart || start >= dayStart else { return nil }
            let title = value("Subject", in: item)
            let location = value("Location", in: item)
            let body = (bodies[itemID(item) ?? ""] ?? "").replacingOccurrences(of: "&amp;", with: "&")
            let link = webLinks(location).first ?? webLinks(body).first(where: isCallLink)
            return Occurrence(title: title.isEmpty ? "(no title)" : title, location: location,
                              link: link?.absoluteString, start: start, end: end,
                              allDay: value("IsAllDayEvent", in: item) == "true")
        }
    }

    private func value(_ name: String, in item: XMLElement) -> String {
        item.children?.first { $0.localName == name }?.stringValue ?? ""
    }

    private func itemID(_ item: XMLElement) -> String? {
        let element = item.children?.first { $0.localName == "ItemId" } as? XMLElement
        return element?.attribute(forName: "Id")?.stringValue
    }

    private func descriptions(for items: [XMLElement]) throws -> [String: String] {
        let ids = items.compactMap(itemID)
        var result: [String: String] = [:]
        for offset in stride(from: 0, to: ids.count, by: 50) {
            let itemIDs = ids[offset..<min(offset + 50, ids.count)].map { id in
                let element = XMLElement(name: "t:ItemId")
                if let attribute = XMLNode.attribute(withName: "Id", stringValue: id) as? XMLNode {
                    element.addAttribute(attribute)
                }
                return element.xmlString
            }.joined()
            let response = try request("""
            <m:GetItem>
              <m:ItemShape><t:BaseShape>IdOnly</t:BaseShape><t:BodyType>HTML</t:BodyType>
                <t:AdditionalProperties><t:FieldURI FieldURI="item:Body"/></t:AdditionalProperties>
              </m:ItemShape>
              <m:ItemIds>\(itemIDs)</m:ItemIds>
            </m:GetItem>
            """)
            let codes = try response.nodes(forXPath: "//*[local-name()='ResponseCode']").compactMap(\.stringValue)
            if codes.isEmpty || codes.contains(where: { $0 != "NoError" }) {
                warnings.insert("Some EWS meeting descriptions could not be loaded")
            }
            for case let item as XMLElement in try response.nodes(forXPath: "//*[local-name()='CalendarItem']") {
                if let id = itemID(item) { result[id] = value("Body", in: item) }
            }
        }
        return result
    }
}

// MARK: - ICS occurrences

func todaysOccurrences(_ events: [[Property]], dayStart: Date, dayEnd: Date) -> [Occurrence] {
    func first(_ event: [Property], _ name: String) -> Property? {
        event.first { $0.name == name }
    }
    func date(_ property: Property) -> ICSDate? {
        parseDate(property.value, tzid: property.params["TZID"])
    }
    func dates(_ event: [Property], _ name: String) -> [Date] {
        event.filter { $0.name == name }.flatMap { property in
            property.value.split(separator: ",").compactMap {
                parseDate(String($0), tzid: property.params["TZID"])?.date
            }
        }
    }

    // Occurrences that were moved or changed are stored as separate events.
    var overridden: [String: Set<Date>] = [:]
    for event in events {
        guard let property = first(event, "RECURRENCE-ID"), let moment = date(property) else { continue }
        overridden[first(event, "UID")?.value ?? "", default: []].insert(moment.date)
        if property.params["RANGE"] != nil {
            warnings.insert("A change to \"this and all following\" events was applied to one event only")
        }
    }

    var result: [Occurrence] = []
    for event in events {
        if first(event, "STATUS")?.value.uppercased() == "CANCELLED" { continue }
        guard let startProperty = first(event, "DTSTART"), let start = date(startProperty) else { continue }
        let title = unescapeText(first(event, "SUMMARY")?.value ?? "")
        let location = unescapeText(first(event, "LOCATION")?.value ?? "")
        let link = meetingLink(event, location: location)

        // All-day length is kept in days, so DST changes do not distort it.
        var duration: TimeInterval = start.allDay ? 86400 : 0
        if let property = first(event, "DTEND"), let end = date(property) {
            duration = end.date.timeIntervalSince(start.date)
        } else if let property = first(event, "DURATION") {
            duration = parseDuration(property.value)
        }
        let days = max(Int((duration / 86400).rounded()), 1)

        var starts = [start.date]
        if let ruleText = first(event, "RRULE")?.value, first(event, "RECURRENCE-ID") == nil {
            if let rule = Rule(ruleText, start: start) {
                starts = rule.occurrences(from: start, before: dayEnd)
            } else {
                warnings.insert("Unsupported repeat rule in \"\(title)\", check it in the calendar")
            }
        }
        if first(event, "RECURRENCE-ID") == nil {
            starts += dates(event, "RDATE")
            let excluded = Set(dates(event, "EXDATE"))
                .union(overridden[first(event, "UID")?.value ?? ""] ?? [])
            starts.removeAll { excluded.contains($0) }
        }

        for moment in Set(starts) {
            let end = start.allDay
                ? Calendar.current.date(byAdding: .day, value: days, to: moment)!
                : moment.addingTimeInterval(duration)
            let overlaps = moment < dayEnd && (end > dayStart || moment >= dayStart)
            if overlaps {
                result.append(Occurrence(title: title.isEmpty ? "(no title)" : title, location: location, link: link,
                                         start: moment, end: end, allDay: start.allDay))
            }
        }
    }
    return result
}

// MARK: - Output

// An optional argument (yyyy-MM-dd) shows another day.
var targetDay = Date()
if CommandLine.arguments.count > 1 {
    let digits = CommandLine.arguments[1].replacingOccurrences(of: "-", with: "")
    guard let parsed = parseDate(digits, tzid: nil) else { fail("Date must look like yyyy-MM-dd") }
    targetDay = parsed.date
}

let dayStart = Calendar.current.startOfDay(for: targetDay)
let dayEnd = Calendar.current.date(byAdding: .day, value: 1, to: dayStart)!

func loadOccurrences(dayStart: Date, dayEnd: Date) -> [Occurrence] {
    let settings = readSettings()
    let override = ProcessInfo.processInfo.environment["ICS_URL"].flatMap { $0.isEmpty ? nil : $0 }
    if override == nil, settings["EWS_URL"] != nil || settings["EWS_USER"] != nil {
        guard let endpoint = settings["EWS_URL"], let user = settings["EWS_USER"] else {
            fail("Set both EWS_URL and EWS_USER in \(configPath)")
        }
        do {
            return try ExchangeCalendar(url: endpoint, user: user).occurrences(dayStart: dayStart, dayEnd: dayEnd)
        } catch {
            fail(error.localizedDescription)
        }
    }
    guard let source = override ?? settings["CALENDAR_URL"] else {
        fail("No calendar link. Add the line CALENDAR_URL=<link> to \(configPath)")
    }
    let lines = unfold(download(source))
    guard lines.contains(where: { $0.hasPrefix("BEGIN:VCALENDAR") || $0.hasPrefix("\u{FEFF}BEGIN:VCALENDAR") }) else {
        fail("The link did not return an ICS calendar")
    }
    return todaysOccurrences(parseEvents(lines), dayStart: dayStart, dayEnd: dayEnd)
}

let occurrences = loadOccurrences(dayStart: dayStart, dayEnd: dayEnd).sorted {
    if $0.allDay != $1.allDay { return $0.allDay }
    if $0.start != $1.start { return $0.start < $1.start }
    return $0.title < $1.title
}

let titleFormatter = DateFormatter()
titleFormatter.locale = Locale(identifier: "ru_RU")
titleFormatter.dateFormat = "EEEE, d MMMM"

let timeFormatter = DateFormatter()
timeFormatter.locale = Locale(identifier: "en_US_POSIX")
timeFormatter.dateFormat = "HH:mm"

func formatTime(_ date: Date) -> String {
    // Mark times that belong to a neighbouring day.
    if date < dayStart || date > dayEnd {
        let formatter = DateFormatter()
        formatter.dateFormat = "dd.MM HH:mm"
        return formatter.string(from: date)
    }
    return date == dayEnd ? "24:00" : timeFormatter.string(from: date)
}

print("📅 \(titleFormatter.string(from: dayStart))")
print("━━━━━━━━━━━━━━━━━━━━━━")

if occurrences.isEmpty {
    print("✨ No events")
} else {
    let now = Date()
    for item in occurrences {
        let marker: String
        let time: String
        if item.allDay {
            marker = "🗓"
            time = "All day    "
        } else {
            marker = item.end <= now ? "✅" : (item.start <= now ? "🔴" : "🕒")
            time = item.end == item.start
                ? formatTime(item.start)
                : "\(formatTime(item.start))–\(formatTime(item.end))"
        }
        print("\(marker) \(time)  \(item.title)")
        // A location that is only the link itself is not repeated.
        if !item.location.isEmpty && item.location != item.link { print("      📍 \(item.location)") }
        if let link = item.link { print("      🔗 \(link)") }
    }
    print("")
    print("Total: \(occurrences.count)")
}

for warning in warnings.sorted() {
    print("⚠️  \(warning)")
}
