import shared.Chapters
import shared.Naming as FileNaming
import Tmdb

## Which TMDB episode a video is, and the names Jellyfin expects for it.
Naming :: {}.{

	## `numbers` is missing for anything but numbered episodes. ZDF reports a
	## film's own title as its series, so `series` alone doesn't mean episode.
	Video : { id : Str, title : Str, series : Str, numbers : Try({ season : U64, episode : U64 }, [Missing]), date : Str }

	## `folder` is relative, and empty for the current folder.
	Target : { folder : Str, stem : Str }

	## Spelling, punctuation and case differ between TMDB and the video's site.
	normalize : Str -> List(U8)
	normalize = |title|
		Str.to_utf8(Str.with_ascii_lowercased(title)).keep_if(|byte| (byte >= 97 and byte <= 122) or (byte >= 48 and byte <= 57))

	only : List(a) -> Try(a, [NoMatch])
	only = |candidates|
		match candidates {
			[single] => Ok(single)
			_ => Err(NoMatch)
		}

	## The numbering differs between sites and TMDB (ZDF e.g. counts years as
	## seasons) but the air date rarely does. The title decides between several
	## episodes of one day, and finds those TMDB dates differently.
	find_episode : List(Tmdb.Episode), Video -> Try(Tmdb.Episode, [NoMatch])
	find_episode = |episodes, video| {
		title = normalize(video.title)
		by_title = |candidates| only(candidates.keep_if(|episode| !title.is_empty() and normalize(episode.title) == title))
		same_day = episodes.keep_if(|episode| !Str.is_empty(video.date) and Str.replace_each(episode.air_date, "-", "") == video.date)
		match same_day {
			[] => by_title(episodes)
			[single] => Ok(single)
			_ => by_title(same_day)
		}
	}

	pad : U64 -> Str
	pad = |number| Chapters.pad_left(number, 2)

	tmdb_target : Tmdb.ShowInfo, Tmdb.Episode -> Target
	tmdb_target = |show, episode| {
		name = FileNaming.suggest_file_name(show.name)
		year = if (Str.is_empty(show.year)) "" else " (${show.year})"
		{
			folder: "${name}${year} [tmdbid-${show.id.to_str()}]/Season ${pad(episode.season)}",
			stem: "${name} S${pad(episode.season)}E${pad(episode.number)}",
		}
	}

	## The site's own names, for everything TMDB can't name.
	site_target : Video -> Target
	site_target = |video| {
		prefix = video.numbers.map_ok(|{ season, episode }| "${video.series} - S${pad(season)}E${pad(episode)} - ") ?? ""
		stem = FileNaming.suggest_file_name("${prefix}${video.title}")
		{ folder: "", stem: if (Str.is_empty(stem)) video.id else stem }
	}
}

episode : U64, U64, Str, Str -> Tmdb.Episode
episode = |season, number, title, air_date| { season, number, title, air_date }

video : Str, Str -> Naming.Video
video = |title, date| { id: "x", title, series: "S", numbers: Ok({ season: 2026, episode: 3 }), date }

# The same day under another title.
expect Naming.find_episode([episode(12, 3, "Die Aufrüstungs-Anstalt", "2025-04-08"), episode(12, 4, "B", "2025-05-27")], video("Die Anstalt vom 8. April 2025", "20250408")) == Ok(episode(12, 3, "Die Aufrüstungs-Anstalt", "2025-04-08"))
# Two episodes of one day.
expect Naming.find_episode([episode(0, 1, "Extra", "2026-01-30"), episode(13, 1, "Die Prüf-Anstalt", "2026-01-30")], video("Die Prüf-Anstalt", "20260130")) == Ok(episode(13, 1, "Die Prüf-Anstalt", "2026-01-30"))
expect Naming.find_episode([episode(0, 1, "Extra", "2026-01-30"), episode(13, 1, "Die Prüf-Anstalt", "2026-01-30")], video("Neu", "20260130")) == Err(NoMatch)
# Another day under the same title.
expect Naming.find_episode([episode(11, 3, "Gastro – Hühnerfrikassee & Co.", "2024-08-27")], video("Gastro: Hühnerfrikassee & Co.", "20240917")) == Ok(episode(11, 3, "Gastro – Hühnerfrikassee & Co.", "2024-08-27"))
# The same title twice, on neither day.
expect Naming.find_episode([episode(5, 1, "Weltweit", "2023-08-01"), episode(18, 2, "Weltweit", "2025-12-16")], video("Weltweit", "20240101")) == Err(NoMatch)
# Unknown dates and unusable titles never match each other.
expect Naming.find_episode([episode(1, 1, "???", "")], video("!", "")) == Err(NoMatch)

expect Naming.tmdb_target({ id: 241109, name: "BesserEsser", year: "2022" }, episode(18, 3, "Die Tricks von ALDI", "2026-01-27")) == { folder: "BesserEsser (2022) [tmdbid-241109]/Season 18", stem: "BesserEsser S18E03" }
expect Naming.site_target(video("Wo?", "")) == { folder: "", stem: "S - S2026E03 - Wo" }
expect Naming.site_target({ ..video("Sudan: Hungersnot", ""), numbers: Err(Missing) }) == { folder: "", stem: "Sudan - Hungersnot" }
