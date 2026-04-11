#!/usr/bin/env bash

# Required parameters:
# @raycast.schemaVersion 1
# @raycast.title clean-downloads
# @raycast.mode fullOutput

# Optional parameters:
# @raycast.icon 🧹
# @raycast.packageName Tools

# Documentation:
# @raycast.description Moves all items in your Downloads folder to Trash and shows statistics (same as clean-folder with ~/Downloads).
# @raycast.author Andrey Matveev

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
exec swift "$SCRIPT_DIR/clean-folder.swift" "$HOME/Downloads"
