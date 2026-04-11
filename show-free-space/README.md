# show-free-space

A small macOS utility that prints **disk space** for the boot volume: volume name, total capacity, used space (with percentage), and free space (with percentage). Capacities are shown in GB/TB via `ByteCountFormatter`. Free space uses `volumeAvailableCapacityForImportantUsage`, which matches how macOS treats space that is still usable for normal work.

## What is here

| File | Role |
|------|------|
| `show-free-space.swift` | Raycast-ready Swift script. **No arguments** — it always reads stats for the root filesystem (`/`). |

## How to run (terminal)

```bash
swift /path/to/show-free-space/show-free-space.swift
```

You need Swift on your `PATH` (Xcode Command Line Tools or Xcode is enough on macOS).

## How this connects to Raycast

This file follows the [Raycast Script Commands](https://github.com/raycast/script-commands) convention: metadata lives in comments at the top of the script so Raycast knows the title, icon, mode, and description.

1. Install the **Script Commands** extension in Raycast if you have not already.
2. Open Raycast → **Extensions** → **Script Commands** → **Script Directories**, and add the folder that contains `show-free-space` (or add this directory itself).
3. Raycast will index `show-free-space.swift` as a command (after a refresh / reload if needed).

Run it from Raycast’s root search like any other extension. Output uses **full output** mode so the volume summary appears in Raycast after the script finishes.

## Author

Andrey Matveev
