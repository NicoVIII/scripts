#!/bin/bash
# Download videos from the ZDF Mediathek, named for Jellyfin with TMDB metadata.
# Usage: ./zdf_download.sh <url>...
exec roc "$(dirname "$(realpath "$0")")/zdf_download/main.roc" "$@"
