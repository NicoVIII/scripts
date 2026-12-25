#!/bin/bash
# Download videos with yt-dlp, episodes named for Jellyfin with TMDB metadata.
# Usage: ./video_download.sh <url>...
exec roc "$(dirname "$(realpath "$0")")/video_download/main.roc" "$@"
