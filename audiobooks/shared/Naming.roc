import Chapters

## The scheme for series episodes: title "<series> <number> - <episode>", file
## name the same but with a file-safe series name and a zero-padded number,
## stored in "<series>/<number> - <episode>/".
Naming :: {}.{

	## Characters Windows and SMB shares reject in file names.
	forbidden_chars : List(Str)
	forbidden_chars = ["\\", "/", ":", "*", "?", "\"", "<", ">", "|"]

	## The `Err` explains the problem so a prompt can ask again.
	check_file_name : Str -> Try(Str, Str)
	check_file_name = |name| {
		found = forbidden_chars.keep_if(|char| Str.contains(name, char))
		if Str.is_empty(name) {
			Err("The file name is empty.")
		} else if !found.is_empty() {
			Err("'${name}' contains ${Str.join_with(found, " ")}, which Windows/SMB reject in file names.")
		} else if Str.to_utf8(name).any(|byte| byte < 32) {
			Err("'${name}' contains control characters.")
		} else if Str.ends_with(name, ".") or Str.ends_with(name, " ") {
			Err("'${name}' ends with a dot or space, which Windows drops.")
		} else {
			Ok(name)
		}
	}

	trim_end_dots : Str -> Str
	trim_end_dots = |name| {
		trimmed = Str.trim(Str.drop_suffix(name, "."))
		if trimmed == name name else trim_end_dots(trimmed)
	}

	## A name `check_file_name` accepts, as close to `name` as possible, or an
	## empty one if nothing is left. Separators become dashes, so the words
	## around them stay apart; the rest is dropped.
	suggest_file_name : Str -> Str
	suggest_file_name = |name| {
		dashed = [(": ", " - "), (":", "-"), ("/", "-"), ("\\", "-")].fold(name, |text, (from, to)| Str.replace_each(text, from, to))
		printable = Str.from_utf8_lossy(Str.to_utf8(dashed).keep_if(|byte| byte >= 32))
		allowed = forbidden_chars.fold(printable, |text, char| Str.replace_each(text, char, ""))
		words = allowed.split_on(" ").drop_if(Str.is_empty)
		trim_end_dots(Str.join_with(words, " "))
	}

	## Episode titles often start with the series name ("Die drei ??? und der
	## Geisterbunker"), which the full title would repeat.
	elide_series : Str, Str -> Str
	elide_series = |episode, series|
		match Str.drop_prefix_caseless_ascii(episode, series) {
			Ok(rest) if !Str.is_empty(series) and Str.starts_with(rest, " ") => "...${rest}"
			_ => episode
		}

	starts_lowercase : Str -> Bool
	starts_lowercase = |text|
		match Str.to_utf8(text).first() {
			Ok(byte) => byte >= 97 and byte <= 122
			Err(_) => False
		}

	## Releases tag e.g. "Folge 214: und der Geisterbunker", "Folge 238:
	## Falsche Schuld (Folge 238)", "39 - Die geheime Macht der Zauberflöte" or
	## "072/Die Laser-Falle". Tags vary between releases, so this only
	## suggests prompt defaults. German titles start capitalized, so a lowercase
	## start means the release cut off the series name.
	parse_album : Str -> Try({ number : U64, episode : Str }, [NoMatch])
	parse_album = |album| {
		split_number = |separator| {
			parts = Str.split_first(album, separator).map_err(|_| NoMatch)?
			number = U64.from_str(Str.drop_prefix(parts.before, "Folge ")).map_err(|_| NoMatch)?
			Ok({ number, rest: parts.after })
		}
		found = [": ", " - ", "/"].keep_oks(split_number).first().map_err(|_| NoMatch)?
		episode = Str.drop_suffix(found.rest, " (Folge ${found.number.to_str()})")
		Ok({ number: found.number, episode: if (starts_lowercase(episode)) "... ${episode}" else episode })
	}

	title : { series : Str, number : U64, episode : Str } -> Str
	title = |parts| "${parts.series} ${parts.number.to_str()} - ${parts.episode}"

	episode_folder : { padding : U64, number : U64, episode : Str } -> Str
	episode_folder = |parts| "${Chapters.pad_left(parts.number, parts.padding)} - ${parts.episode}"

	## The number of an `episode_folder`, whatever its padding.
	folder_number : Str -> Try(U64, [NoMatch])
	folder_number = |folder| {
		parts = Str.split_first(folder, " - ").map_err(|_| NoMatch)?
		U64.from_str(parts.before).map_err(|_| NoMatch)
	}

	file_stem : { file_series : Str, padding : U64, number : U64, episode : Str } -> Str
	file_stem = |parts| "${parts.file_series} ${Chapters.pad_left(parts.number, parts.padding)} - ${parts.episode}"
}

expect Naming.check_file_name("Die drei ??? 214").is_err()
expect Naming.check_file_name("a.") == Err("'a.' ends with a dot or space, which Windows drops.")
expect Naming.check_file_name("Die drei Fragezeichen 214 - ... und der Geisterbunker.mka") == Ok("Die drei Fragezeichen 214 - ... und der Geisterbunker.mka")

expect Naming.suggest_file_name("Warum haben Schafe Locken?") == "Warum haben Schafe Locken"
expect Naming.suggest_file_name("Wer ist \"X\" ? Teil 2") == "Wer ist X Teil 2"
expect Naming.suggest_file_name("Mini-Fall/Alarm: Die Ritter kommen ...") == "Mini-Fall-Alarm - Die Ritter kommen"
expect Naming.suggest_file_name("... und der Geisterbunker?") == "... und der Geisterbunker"
expect Naming.suggest_file_name("???") == ""
expect {
	names = ["a?.", "a. ?", "a:", "a/b\\c", "x\ty", "<a|b>*", ". . ?"]
	names.map(Naming.suggest_file_name).drop_if(Str.is_empty).all(|name| Naming.check_file_name(name).is_ok())
}

expect Naming.elide_series("Die drei ??? und der Geisterbunker", "Die drei ???") == "... und der Geisterbunker"
expect Naming.elide_series("TKKGs Geheimnis", "TKKG") == "TKKGs Geheimnis"

expect Naming.parse_album("Folge 214: und der Geisterbunker") == Ok({ number: 214, episode: "... und der Geisterbunker" })
expect Naming.parse_album("Folge 238: Falsche Schuld (Folge 238)") == Ok({ number: 238, episode: "Falsche Schuld" })
expect Naming.parse_album("39 - Die geheime Macht der Zauberflöte") == Ok({ number: 39, episode: "Die geheime Macht der Zauberflöte" })
expect Naming.parse_album("072/Die Laser-Falle") == Ok({ number: 72, episode: "Die Laser-Falle" })
expect Naming.parse_album("Adventskalender - 24 Tage im Weihnachtszirkus") == Err(NoMatch)
expect Naming.parse_album("Der Hobbit") == Err(NoMatch)

expect Naming.folder_number("007 - x - y") == Ok(7)
expect Naming.folder_number("source") == Err(NoMatch)
expect Naming.file_stem({ file_series: "Die drei Fragezeichen", padding: 3, number: 7, episode: "x" }) == "Die drei Fragezeichen 007 - x"
expect Naming.episode_folder({ padding: 3, number: 7, episode: "x" }) == "007 - x"
