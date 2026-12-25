#!/usr/bin/env bash
# Usage: zdf_download.sh <url>...
set -euo pipefail

: "${1:?usage: zdf_download.sh <url>...}"

# No --format: yt-dlp's default is the best quality and already prefers the main
# audio over the audio description.
# The prefix only exists for numbered episodes; a film's series is its own title.
exec yt-dlp \
    --remux-video mkv \
    --sub-langs all \
    --sub-format vtt/best \
    --convert-subs srt \
    --embed-subs \
    --embed-metadata \
    --parse-metadata '%(series)s - S%(season_number)02dE%(episode_number)02d - :(?P<episode_prefix>.+ - S\d+E\d+ - )' \
    --output '%(episode_prefix|)s%(title)s.%(ext)s' \
    -- "$@"
