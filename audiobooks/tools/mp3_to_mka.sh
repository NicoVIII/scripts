#!/bin/bash
# Pack a folder of per-chapter MP3 files and a cover into a chaptered .mka.
# Usage: ./mp3_to_mka.sh [--title <title>] [--language <code>] [--keep-chapter-names] <mp3_folder> <cover_image> <output.mka>
exec roc "$(dirname "$(realpath "$0")")/mp3_to_mka/main.roc" "$@"
