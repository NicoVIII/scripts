# Videos

## video_download

Downloads videos into the current folder, one after the other:

```sh
video_download.sh <url>...
```

You get an `.mkv` per video in the best quality on offer, with the subtitles embedded if there are any. The URL of a series page downloads every episode of it. All videos are looked up first, including any questions to you, so the downloads can then run unattended. A URL or video that fails doesn't stop the others; the failed ones are listed at the end. Videos that are already there are skipped, and an interrupted download continues when you run the same command again.

Episodes are named for Jellyfin, with the season and number from [TMDB](https://www.themoviedb.org/):

```
BesserEsser (2022) [tmdbid-241109]/Season 18/BesserEsser S18E03.mkv
```

For each new series you are asked once which TMDB show it is. The site's name for it can differ, so you can also search for another one: "Tricks der Lebensmittelindustrie" is "Besseresser" there. Episodes are matched by air date, then by title.

Films, clips, and episodes TMDB doesn't have keep the site's names, such as `<series> - S01E05 - <title>.mkv`.

It is made for and tested with the ZDF Mediathek. Other sites work as far as [yt-dlp supports them](https://github.com/yt-dlp/yt-dlp/blob/master/supportedsites.md), but a video is only looked up on TMDB if yt-dlp reports both its season and its episode number. In the ARD Mediathek these are often missing.

### Setup

It needs `yt-dlp`, `ffmpeg` and `roc` (see the [README](../README.md#roc-scripts)). If a download suddenly fails, update `yt-dlp` first: it has to follow changes to the sites.

Create a free [TMDB API key](https://www.themoviedb.org/settings/api) and put it into the first line of `~/.config/videos/download.toml`:

```toml
tmdb_api_key = "<key>"
```

The script adds your answers below it. To change one, edit or delete its table. `tmdb` is the number in the show's TMDB URL, or `"none"` to keep the site's names:

```toml
["Tricks der Lebensmittelindustrie"]
tmdb = 241109
```
