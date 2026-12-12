# focus-time

Prints the time spent in **macOS Focus mode**: today's total with a list of sessions, totals per day for the last 7 days, and a column chart of these days. The data comes from a log that a Shortcuts automation writes when Focus turns on. Each time is logged as a **12-minute** session.

## What is here

| File | Role |
|------|------|
| `show-focus-time.swift` | Raycast-ready Swift script, shown in Raycast as **`focus-time`**. Takes an **optional argument**: the number of days to show (1–366, default 7). |

## Setup

In the **Shortcuts** app, open **Automation** and create an automation with the Focus trigger for turning on, one for each mode you want to track. Set it to run immediately and add the **Run Shell Script** action. Menu names may differ between macOS versions. If the script does not run, allow running scripts in Shortcuts settings (**Advanced** tab). No automation for turning off is needed.

The command writes two lines at once: `on` with the current time and `off` with the time 12 minutes later:

```bash
dir="/path/to/show-focus-time/logs"; now=$(date +%s); mkdir -p "$dir" && printf '%s,on,Work\n%s,off,Work\n' "$now" "$((now + 12*60))" >> "$dir/focus-log.csv"
```

The log is `logs/focus-log.csv` in the folder of the script. The command creates the `logs` folder if it is missing. Shortcuts does not run the command from the folder of the script, so replace `/path/to` with the full path to it. If you move the folder, update the command and move the log with it. The log holds personal data, so the whole `logs` folder is listed in `.gitignore`.

Replace `Work` with the name of the mode. With a single mode you may leave the name out.

The length is set only in the command: `12*60` is 12 minutes in seconds. The script takes the start and the end of each session from the log, so changing the length does not affect earlier sessions.

To check the setup, turn Focus on, then look for two new lines in `logs/focus-log.csv`.

## How to run (terminal)

```bash
swift /path/to/show-focus-time/show-focus-time.swift
```

To show another number of days:

```bash
swift /path/to/show-focus-time/show-focus-time.swift 30
```

The `FOCUS_LOG` environment variable sets another log file.

You need Swift on your `PATH` (Xcode Command Line Tools or Xcode is enough on macOS).

## How this connects to Raycast

This file follows the [Raycast Script Commands](https://github.com/raycast/script-commands) convention.

1. Open Raycast → **Extensions** → **Script Commands** → **Script Directories**, and add the folder that contains `show-focus-time`.
2. Run **`focus-time`** from Raycast's root search. Output uses **full output** mode.

## Limitations

- Time before the automation was set up is not known.
- Turning Focus off does not change the logged session.
- A running session is counted up to the current time.
- Sessions are not merged: if Focus is turned on again before the previous session ends, the shared time is counted twice.
- The two lines of a session must follow each other in the log. Other lines are skipped with a warning.
- The chart is scaled to the busiest day of the shown period, so bar heights from different runs are not comparable. Periods longer than 7 days are split into several rows.

## Author

Andrey Matveev
