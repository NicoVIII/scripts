#!/bin/bash
# Interactively name a folder of per-chapter MP3 files and pack it with a cover
# into a chaptered .mka.
# Usage: ./mp3_to_library.sh <mp3_folder> [<cover_image>]
exec roc "$(dirname "$(realpath "$0")")/mp3_to_library/main.roc" "$@"
