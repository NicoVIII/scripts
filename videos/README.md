# Videos

## zdf_download

Downloads a video from the ZDF Mediathek into the current folder:

```sh
zdf_download.sh <url>...
```

You get one `.mkv` in the best quality on offer, with the subtitles embedded if the video has any. Numbered episodes are named `<series> - S01E02 - <title>.mkv`, everything else `<title>.mkv`.

The URL of a series page downloads every episode of it.

Needs `yt-dlp` and `ffmpeg`. If a download suddenly fails, update `yt-dlp` first: it has to follow changes to the ZDF site.
