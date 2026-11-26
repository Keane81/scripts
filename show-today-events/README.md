# my-day

Prints **today's events** from an ICS calendar as a list: time, title, location, and meeting link. All-day events come first, the rest are sorted by start time. Times are shown in your Mac's time zone.

Markers: ✅ finished, 🔴 in progress, 🕒 upcoming, 🗓 all day.

## What is here

| File | Role |
|------|------|
| `show-today-events.swift` | Raycast-ready Swift script, shown in Raycast as **`my-day`**. **No arguments** are needed: it reads the calendar link from the config file. |

## Meeting links

The link (🔗) is taken from the first of these that has one:

1. Conference fields (`CONFERENCE`, `X-GOOGLE-CONFERENCE`, `X-MICROSOFT-SKYPETEAMSMEETINGURL`).
2. The event location.
3. A KTalk or Zoom link in the `URL` field.
4. A KTalk (`ktalk.ru`) or Zoom (`zoom.us`, `zoom.com`) link in the description. Help pages and KTalk recordings are skipped.
5. Any other link in the `URL` field.

## Setup

Create `show-today-events.config` next to the script with this line:

```
CALENDAR_URL=https://example.com/calendar.ics
```

To create and open the file, run this from the repository root:

```bash
touch show-today-events/show-today-events.config && chmod 600 show-today-events/show-today-events.config && open -e show-today-events/show-today-events.config
```

The link usually gives read access to the whole calendar, so the config file is listed in `.gitignore`. Do not commit it.

`https://`, `http://`, `webcal://`, and a path to a local `.ics` file all work. The `ICS_URL` environment variable overrides the file.

## How to run (terminal)

```bash
swift /path/to/show-today-events/show-today-events.swift
```

To show another day, pass a date:

```bash
swift /path/to/show-today-events/show-today-events.swift 2026-12-01
```

You need Swift on your `PATH` (Xcode Command Line Tools or Xcode is enough on macOS).

## How this connects to Raycast

This file follows the [Raycast Script Commands](https://github.com/raycast/script-commands) convention.

1. Open Raycast → **Extensions** → **Script Commands** → **Script Directories**, and add the folder that contains `show-today-events`.
2. Run **`my-day`** from Raycast's root search. Output uses **full output** mode.

The calendar is downloaded on every run. If the server answers with a 5xx error, the script tries up to three times.

## Limitations

- Daily, weekly, monthly, and yearly repeat rules are supported, including excluded and moved occurrences. Rarer rules (hourly, by week number, by day of year) are not expanded: the script prints a warning.
- Common Windows time zone names (used by Outlook) are recognized. For an unknown time zone, the event time is silently read as local time.
- Changes applied to "this and all following" occurrences (`RANGE=THISANDFUTURE`) affect only one occurrence.

## Author

Andrey Matveev
