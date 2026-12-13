import pf.Path
import pf.Stdout
import Aac
import Chapters
import Cover
import Entry
import FolderToMka
import Mkvmerge
import Naming
import Prompt
import Series
import WorkDir

## Turns a folder of per-chapter audio files and a cover image into a library
## entry: "<library>/<series>/<number> - <episode>/" holding the AAC working
## copy, with the chaptered source .mka in its "source/" folder. Interactive,
## shared by the <format>_to_library workflows.
AddToLibrary :: {}.{

	## Validated before the slow merge so a typo doesn't waste it.
	ask_language! : () => Try(Str, _)
	ask_language! = || {
		known = Mkvmerge.known_languages!()?
		Prompt.ask_valid!(
			"Language (ISO 639 code, e.g. ger or de; empty to skip)",
			"",
			|answer| Mkvmerge.check_language(known, answer),
		)
	}

	parse_number : Str -> Try(U64, Str)
	parse_number = |answer| U64.from_str(answer).map_err(|_| "'${answer}' is not a number.")

	## Shows the shortened chapter names, if the cleanup changes any, and lets
	## them be declined.
	ask_chapter_names! : List(Str) => Try(List(Str), _)
	ask_chapter_names! = |names| {
		cleaned = Chapters.clean(names)
		if cleaned == names {
			return Ok(names)
		}
		Stdout.line!("Chapter names without what they all repeat:")?
		Stdout.line!(Str.join_with(cleaned.map_with_index(|name, index| "  ${(index + 1).to_str()}) ${name}"), "\n"))?
		use_cleaned = Prompt.ask_parsed!("Use these instead of e.g. '${names.first() ?? ""}'? (y/n)", "y", Prompt.parse_yes_no)?
		Ok(if (use_cleaned) cleaned else names)
	}

	## The same split as encode_audio_on_nas uses for audiobooks and audio dramas.
	presets : List({ label : Str, detail : Str, value : Str })
	presets = [
		{ label: "audiobook", detail: "48k", value: "48k" },
		{ label: "audio drama", detail: "64k", value: "64k" },
	]

	ask_bitrate! : () => Try(Str, _)
	ask_bitrate! = || Prompt.choose!("Working copy bitrate", presets, "enter a bitrate like 56k", Aac.check_bitrate)

	## Only asks when `value` can't be used as is.
	ask_file_safe! : Str, Str => Try(Str, _)
	ask_file_safe! = |what, value|
		match Naming.check_file_name(value) {
			Ok(_) => Ok(value)
			Err(_) => Prompt.ask_parsed!("'${value}' can't be used in file names. File-safe ${what}", Naming.suggest_file_name(value), Naming.check_file_name)
		}

	## Settings of a series not set up yet are asked once and offered for saving.
	ask_series_settings! : List({ name : Str, file_name : Str, padding : U64, bitrate : Str, language : Try(Str, [Missing]) }), Str => Try({ name : Str, file_name : Str, padding : U64, bitrate : Str, language : Str }, _)
	ask_series_settings! = |known, series|
		match Series.find(known, series) {
			Ok(settings) => {
				language = match settings.language {
					Ok(code) => Mkvmerge.check_language(Mkvmerge.known_languages!()?, code).map_err(|message| BadSeriesLanguage(settings.name, message))?
					Err(Missing) => ask_language!()?
				}
				Ok({ name: settings.name, file_name: settings.file_name, padding: settings.padding, bitrate: settings.bitrate, language })
			}
			Err(NotFound) => {
				file_name = ask_file_safe!("series name", series)?
				padding = Prompt.ask_parsed!("Pad the number in file names to how many digits", Series.default_padding.to_str(), parse_number)?
				bitrate = ask_bitrate!()?
				language = ask_language!()?
				remember = Prompt.ask_parsed!("Remember this for '${series}' in ${Series.config_file!()?.display()}? (y/n)", "y", Prompt.parse_yes_no)?
				if remember {
					Series.save!({ name: series, file_name, padding, bitrate, language: Ok(language) })?
				}
				Ok({ name: series, file_name, padding, bitrate, language })
			}
		}

	## Tags only seed the defaults, since they vary between releases.
	ask_series! : { infos : List({ album_artist : Try(Str, _), .. }), .. } => Try([Standalone, Series({ name : Str, file_name : Str, padding : U64, bitrate : Str, language : Str })], _)
	ask_series! = |prepared| {
		known = Series.load!()?
		tagged = match prepared.infos.first() {
			Ok({ album_artist: Ok(artist), .. }) => Series.find(known, artist).map_ok(|settings| settings.name) ?? artist
			_ => ""
		}
		# An empty answer takes the tagged series, so "none" needs its own.
		series = Prompt.ask!("Series (- for a standalone book)", tagged)?
		if Str.is_empty(series) or series == "-" {
			Ok(Standalone)
		} else {
			Ok(Series(ask_series_settings!(known, series)?))
		}
	}

	## Suggested answers for `ask_title!`. The title is the episode's in a
	## series.
	title_defaults : [Standalone, Series(_)], { folder : Path, infos : List({ album : Try(Str, _), .. }), .. } -> { number : Str, title : Str }
	title_defaults = |series, prepared|
		match series {
			Standalone => { number: "", title: FolderToMka.default_title(prepared) }
			Series(_) => {
				guess = match prepared.infos.first() {
					Ok({ album: Ok(album), .. }) => Naming.parse_album(album)
					_ => Err(NoMatch)
				}
				guess.map_ok(|parsed| { number: parsed.number.to_str(), title: parsed.episode }) ?? { number: "", title: "" }
			}
		}

	## `folder` is the entry's path below the library folder, `answers` the
	## defaults for asking again.
	ask_title! : [Standalone, Series({ name : Str, file_name : Str, padding : U64, bitrate : Str, language : Str })], { number : Str, title : Str } => Try({ title : Str, file_stem : Str, folder : List(Str), number : [Numbered(U64), Unnumbered], answers : { number : Str, title : Str } }, _)
	ask_title! = |series, defaults|
		match series {
			Standalone => {
				title = Prompt.ask_parsed!("Title", defaults.title, Prompt.non_empty)?
				file_title = ask_file_safe!("title", title)?
				Ok({ title, file_stem: file_title, folder: [file_title], number: Unnumbered, answers: { number: "", title } })
			}
			Series(settings) => {
				number = Prompt.ask_parsed!("Number", defaults.number, parse_number)?
				answer = Prompt.ask_parsed!("Episode title", defaults.title, Prompt.non_empty)?
				episode = Naming.elide_series(answer, settings.name)
				file_episode = ask_file_safe!("episode title", episode)?
				Ok({
					title: Naming.title({ series: settings.name, number, episode }),
					file_stem: Naming.file_stem({ file_series: settings.file_name, padding: settings.padding, number, episode: file_episode }),
					folder: [settings.file_name, Naming.episode_folder({ padding: settings.padding, number, episode: file_episode })],
					number: Numbered(number),
					answers: { number: number.to_str(), title: answer },
				})
			}
		}

	## The library folder must exist, so a typo doesn't create a stray tree.
	ask_library! : () => Try(Path, _)
	ask_library! = ||
		Prompt.ask_valid!(
			"Library folder",
			".",
			|answer|
				match (Path.unix(answer).is_dir!(), Path.unix(answer).absolute!()) {
					(Ok(True), Ok(library)) => Ok(library)
					(Ok(False), _) | (Err(PathErr(NotFound, _)), _) => Err("'${answer}' is not a folder.")
					(Err(err), _) | (_, Err(err)) => Err("Can't check '${answer}': ${Str.inspect(err)}")
				},
		)

	## At most ten lines, since a whole series' folder can turn up here.
	bullet_list : List(Str) -> Str
	bullet_list = |lines| {
		shown = lines.take_first(10).map(|line| "  ${line}")
		hidden = lines.len() - shown.len()
		Str.join_with(if (hidden > 0) shown.append("  ... and ${hidden.to_str()} more") else shown, "\n")
	}

	## What to do about an entry that is in the way. Nothing is the default, so
	## an entry isn't replaced by just pressing Enter.
	ask_conflict! : Path, [Numbered(U64), Unnumbered] => Try([Create, Replace, Rename, Cancel], _)
	ask_conflict! = |entry, number| {
		cancel = { label: "cancel", detail: "leave the library as it is", value: Cancel }
		rename = match number {
			Numbered(_) => { label: "rename", detail: "enter number and title again", value: Rename }
			Unnumbered => { label: "rename", detail: "enter the title again", value: Rename }
		}
		match Entry.status!(entry, number)? {
			Free => Ok(Create)
			Taken({ files, replaceable }) => {
				Stdout.line!("'${entry.display()}' already exists:\n${bullet_list(files)}")?
				if replaceable {
					replace = { label: "replace", detail: "delete all of it once the new one is finished", value: Replace }
					Prompt.choose_only!("What now", [cancel, replace, rename])
				} else {
					Stdout.line!("It holds more than one book, so it can't be replaced.")?
					Prompt.choose_only!("What now", [cancel, rename])
				}
			}
			SameNumber(siblings) => {
				Stdout.line!("The series already has this number:\n${bullet_list(siblings)}")?
				add = { label: "add", detail: "keep both", value: Create }
				Prompt.choose_only!("What now", [cancel, add, rename])
			}
		}
	}

	## Asks for the title until its entry is free or may be replaced.
	ask_target! : Path, [Standalone, Series({ name : Str, file_name : Str, padding : U64, bitrate : Str, language : Str })], { number : Str, title : Str } => Try({ title : Str, file_stem : Str, entry : Path, action : [Create, Replace] }, _)
	ask_target! = |library, series, defaults| {
		named = ask_title!(series, defaults)?
		entry = named.folder.fold(library, |path, part| path.join(part))
		match ask_conflict!(entry, named.number)? {
			Create => Ok({ title: named.title, file_stem: named.file_stem, entry, action: Create })
			Replace => Ok({ title: named.title, file_stem: named.file_stem, entry, action: Replace })
			Rename => ask_target!(library, series, named.answers)
			Cancel => Err(Cancelled)
		}
	}

	## Prints the full path, so the image can be opened to check it.
	confirm_cover! : Str, Path => Try([Use(Path), Declined], _)
	confirm_cover! = |what, path| {
		Stdout.line!("${what}: ${path.display()} (${Cover.details!(path)?})")?
		use_it = Prompt.ask_parsed!("Use this cover? (y/n)", "y", Prompt.parse_yes_no)?
		Ok(if (use_it) Use(path) else Declined)
	}

	ask_folder_cover! : Path => Try([Use(Path), Declined], _)
	ask_folder_cover! = |folder|
		match Cover.in_folder!(folder)? {
			[] => Ok(Declined)
			[image] => confirm_cover!("Found a cover", image)
			images => {
				options = images.map_try!(|path| Cover.details!(path).map_ok(|detail| { label: path.display(), detail, value: Use(path) }))?
				Prompt.choose!("Covers in the folder", options, "n for none of them", |answer| if (Str.caseless_ascii_equals(answer, "n")) Ok(Declined) else Err("Choose a number or n."))
			}
		}

	ask_embedded_cover! : Str, Path => Try([Use(Path), Declined], _)
	ask_embedded_cover! = |audio, work_dir|
		match Cover.extract!(audio, work_dir) {
			Ok(image) => confirm_cover!("Found a cover embedded in the first audio file, extracted to", image)
			Err(NoEmbeddedCover) => Ok(Declined)
			Err(err) => Err(err)
		}

	ask_cover_path! : () => Try(Path, _)
	ask_cover_path! = ||
		Prompt.ask_valid!(
			"Path of the cover image",
			"",
			|answer|
				match Cover.from_path!(Path.unix(answer)) {
					Ok(cover) => Ok(cover.path)
					Err(UnsupportedCover(_)) => Err("The cover must be a .jpg, .jpeg or .png.")
					Err(_) => Err("'${answer}' is not a file.")
				},
		)

	## Searches the folder, then the first audio file, then asks for a path.
	## `use!` gets the confirmed cover, which may only exist until it returns.
	with_found_cover! : { folder : Path, infos : List({ path : Str, .. }), .. }, (Path => Try({}, _)) => Try({}, _)
	with_found_cover! = |prepared, use!|
		match ask_folder_cover!(prepared.folder)? {
			Use(path) => use!(path)
			Declined =>
				WorkDir.in_cwd!(
					|work_dir| {
						first = prepared.infos.first()?
						match ask_embedded_cover!(first.path, work_dir)? {
							Use(path) => use!(path)
							Declined => use!(ask_cover_path!()?)
						}
					},
				)
		}

	make_source! : _, { title : Str, file_stem : Str, language : Str, chapter_names : List(Str), cover : { path : Path, mime_type : Str, attachment_name : Str }, .. }, Path => Try({}, _)
	make_source! = |prepared, spec, folder| {
		source = folder.join("source")
		source.create_all!()?
		# The NAS library skips folders marked like this, so it lists only the
		# working copy.
		source.join(".ignore").write_bytes!([])?
		output = source.join("${spec.file_stem}.mka")
		FolderToMka.write!(prepared, { output, title: spec.title, language: spec.language, chapter_names: spec.chapter_names, cover: spec.cover })
	}

	encode! : { file_stem : Str, bitrate : Str, .. }, Path => Try({}, _)
	encode! = |spec, folder| {
		mka = folder.join("source").join("${spec.file_stem}.mka")
		m4a = folder.join("${spec.file_stem}.m4a")
		Aac.encode!({ input: mka, output: m4a, bitrate: spec.bitrate, cover: True }).map_err(|err| EncodeFailed(mka, m4a, spec.bitrate, err))
	}

	create! : _, _, Path => Try({}, _)
	create! = |prepared, spec, entry| {
		# A half-made entry would be in the way of the next attempt.
		match make_source!(prepared, spec, entry) {
			Ok({}) => {}
			Err(err) => {
				entry.delete_all!()?
				return Err(err)
			}
		}
		# A failed encode keeps the entry: the source is the slow part to make.
		encode!(spec, entry)
	}

	replace! : _, _, Path => Try({}, _)
	replace! = |prepared, spec, entry|
		Entry.replace!(
			entry,
			|folder| {
				make_source!(prepared, spec, folder).map_err(|err| ReplaceFailed(entry, err))?
				# Nothing is kept here, so there is no source to retry with.
				encode!(spec, folder).map_err(|err| match err { EncodeFailed(_, _, _, cause) => ReplaceFailed(entry, cause) })
			},
		)

	add! : _, [Given({ path : Path, mime_type : Str, attachment_name : Str }), Search] => Try({}, _)
	add! = |prepared, cover_choice| {
		library = ask_library!()?
		series = ask_series!(prepared)?
		target = ask_target!(library, series, title_defaults(series, prepared))?
		(bitrate, language) = match series {
			Standalone => (ask_bitrate!()?, ask_language!()?)
			Series(settings) => (settings.bitrate, settings.language)
		}
		finish! = |cover| {
			chapter_names = ask_chapter_names!(FolderToMka.chapter_names(prepared))?
			spec = { title: target.title, file_stem: target.file_stem, bitrate, language, chapter_names, cover }
			match target.action {
				Create => create!(prepared, spec, target.entry)?
				Replace => replace!(prepared, spec, target.entry)?
			}
			Stdout.line!("${if (target.action == Replace) "Replaced" else "Created"} ${target.entry.display()}")
		}
		match cover_choice {
			Given(cover) => finish!(cover)
			Search => with_found_cover!(prepared, |path| finish!(Cover.from_path!(path)?))
		}
	}

	## Packs the `format` files in `folder` into a new library entry, asking for
	## everything else.
	run! : [Flac, Mp3], { folder : Path, cover : [Given(Path), Search] } => Try({}, _)
	run! = |format, input| {
		# Before reading the files, so a typo shows right away.
		cover = match input.cover {
			Given(path) => Given(Cover.from_path!(path)?)
			Search => Search
		}
		match add!(FolderToMka.prepare!(format, input.folder)?, cover) {
			Err(Cancelled) => Stdout.line!("Cancelled, the library is unchanged.")
			result => result
		}
	}

	describe_error : _ -> Try(Str, [Unknown])
	describe_error = |err|
		match err {
			BadSeriesConfig(path, line, message) => Ok("${path.display()}, line ${line.to_str()}: ${message}")
			BadSeriesLanguage(series, message) => Ok("Series '${series}' in series.toml: ${message}")
			EncodeFailed(mka, m4a, bitrate, cause) => {
				reason = Aac.describe_error(cause) ?? Str.inspect(cause)
				Ok("Encoding failed: ${reason}\nThe source is kept; retry with: tools/mka_to_aac.sh '${mka.display()}' ${bitrate} '${m4a.display()}'")
			}
			ReplaceFailed(entry, cause) => {
				reason = Aac.describe_error(cause) ?? Str.inspect(cause)
				Ok("Making the new entry failed: ${reason}\n'${entry.display()}' is unchanged.")
			}
			other =>
				match Entry.describe_error(other) {
					Ok(message) => Ok(message)
					Err(Unknown) => FolderToMka.describe_error(other)
				}
		}
}
