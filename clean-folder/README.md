# clean-folder

Small macOS utilities that move **everything inside a folder** to the system Trash (they are not permanently deleted until you empty Trash). The Swift script prints a short summary: how many files and folders were removed and how much disk space those items used.

## What is here

| File | Role |
|------|------|
| `clean-folder.swift` | Raycast-ready Swift script. Takes **one argument**: a folder path (`~/Downloads/temp`), an absolute path, a path relative to the current working directory, or a **name** that is resolved as `./<name>` first, then `~/Desktop/<name>` if that exists. |
| `clean-desktop.sh` | Bash wrapper: runs the Swift script on **`$HOME/Desktop`**. Handy as a fixed Raycast command without typing a path. |
| `clean-downloads.sh` | Same idea for **`$HOME/Downloads`**. |

The two shell scripts call `clean-folder.swift` in the same directory, so keep all three files together.

## How to run (terminal)

From anywhere, pass the path to the Swift file and the folder to clean:

```bash
swift /path/to/clean-folder/clean-folder.swift ~/Desktop/old-stuff
```

Wrappers (make sure they are executable: `chmod +x *.sh`):

```bash
/path/to/clean-folder/clean-desktop.sh
/path/to/clean-folder/clean-downloads.sh
```

You need Swift on your `PATH` (Xcode Command Line Tools or Xcode is enough on macOS).

## How this connects to Raycast

These files follow the [Raycast Script Commands](https://github.com/raycast/script-commands) convention: metadata lives in comments at the top of each script so Raycast knows the title, icon, mode, arguments, and description.

1. Install the **Script Commands** extension in Raycast if you have not already.
2. Open Raycast → **Extensions** → **Script Commands** → **Script Directories**, and add the folder that contains this `clean-folder` directory (or add this directory itself).
3. Raycast will index `clean-folder.swift`, `clean-desktop.sh`, and `clean-downloads.sh` as separate commands (after a refresh / reload if needed).

- **`clean-folder`** appears with a text argument field (Raycast `argument1`) for the target folder.
- **`clean-desktop`** and **`clean-downloads`** run with no extra input; they always target Desktop and Downloads respectively.

Run commands from Raycast’s root search like any other extension. Output uses **full output** mode so the statistics show in Raycast after the script finishes.

## Author

Andrey Matveev
