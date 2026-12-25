# Videos

## zdf_download

Downloads videos from the ZDF Mediathek into the current folder:

```sh
zdf_download.sh <url>...
```

You get an `.mkv` per video in the best quality on offer, with the subtitles embedded if there are any. The URL of a series page downloads every episode of it. Episodes that are already there are skipped, and an interrupted download continues when you run the same command again.

Episodes are named for Jellyfin, with the season and number from [TMDB](https://www.themoviedb.org/):

```
BesserEsser (2022) [tmdbid-241109]/Season 18/BesserEsser S18E03.mkv
```

For each new series you are asked once which TMDB show it is. ZDF's name for it can differ, so you can also search for another one: "Tricks der Lebensmittelindustrie" is "Besseresser" there. Episodes are matched by air date, then by title.

Films, clips, and episodes TMDB doesn't have keep ZDF's names, such as `<series> - S01E05 - <title>.mkv`.

### Setup

It needs `yt-dlp`, `ffmpeg` and `roc` (see the [README](../README.md#roc-scripts)). If a download suddenly fails, update `yt-dlp` first: it has to follow changes to the ZDF site.

Create a free [TMDB API key](https://www.themoviedb.org/settings/api) and put it into the first line of `~/.config/videos/zdf.toml`:

```toml
tmdb_api_key = "<key>"
```

The script adds your answers below it. To change one, edit or delete its table. `tmdb` is the number in the show's TMDB URL, or `"none"` to keep ZDF's names:

```toml
["Tricks der Lebensmittelindustrie"]
tmdb = 241109
```
