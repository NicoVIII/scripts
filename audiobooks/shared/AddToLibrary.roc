import pf.Path
import pf.Stdout
import Aac
import Chapters
import Cover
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

	## Tags only seed the defaults, since they vary between releases. `folder` is
	## the entry's path below the library folder.
	ask_naming! : { folder : Path, infos : List({ album : Try(Str, _), album_artist : Try(Str, _), .. }), .. } => Try({ title : Str, file_stem : Str, folder : List(Str), bitrate : Str, language : Str }, _)
	ask_naming! = |prepared| {
		infos = prepared.infos
		known = Series.load!()?
		tagged_series = match infos.first() {
			Ok({ album_artist: Ok(artist), .. }) => Series.find(known, artist).map_ok(|settings| settings.name) ?? artist
			_ => ""
		}
		# An empty answer takes the tagged series, so "none" needs its own.
		series = Prompt.ask!("Series (- for a standalone book)", tagged_series)?
		if Str.is_empty(series) or series == "-" {
			title = Prompt.ask_parsed!("Title", FolderToMka.default_title(prepared), Prompt.non_empty)?
			file_title = ask_file_safe!("title", title)?
			return Ok({ title, file_stem: file_title, folder: [file_title], bitrate: ask_bitrate!()?, language: ask_language!()? })
		}
		settings = ask_series_settings!(known, series)?
		guess = match infos.first() {
			Ok({ album: Ok(album), .. }) => Naming.parse_album(album)
			_ => Err(NoMatch)
		}
		number = Prompt.ask_parsed!("Number", guess.map_ok(|parsed| parsed.number.to_str()) ?? "", parse_number)?
		episode = Naming.elide_series(Prompt.ask_parsed!("Episode title", guess.map_ok(|parsed| parsed.episode) ?? "", Prompt.non_empty)?, settings.name)
		file_episode = ask_file_safe!("episode title", episode)?
		Ok({
			title: Naming.title({ series: settings.name, number, episode }),
			file_stem: Naming.file_stem({ file_series: settings.file_name, padding: settings.padding, number, episode: file_episode }),
			folder: [settings.file_name, Naming.episode_folder({ padding: settings.padding, number, episode: file_episode })],
			bitrate: settings.bitrate,
			language: settings.language,
		})
	}

	join_all : Path, List(Str) -> Path
	join_all = |base, parts| parts.fold(base, |path, part| path.join(part))

	## The library folder must exist, so a typo doesn't create a stray tree.
	ask_entry! : List(Str) => Try(Path, _)
	ask_entry! = |folder|
		Prompt.ask_valid!(
			"Library folder",
			".",
			|answer| {
				entry = join_all(Path.unix(answer), folder)
				match (Path.unix(answer).is_dir!(), entry.exists!()) {
					(Ok(True), Ok(False)) => Ok(entry)
					(Ok(True), Ok(True)) => Err("'${entry.display()}' already exists.")
					(Ok(False), _) => Err("'${answer}' is not a folder.")
					(Err(err), _) | (_, Err(err)) => Err("Can't check '${answer}': ${Str.inspect(err)}")
				}
			},
		)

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

	add! : _, { path : Path, mime_type : Str, attachment_name : Str } => Try({}, _)
	add! = |prepared, cover| {
		chapter_names = ask_chapter_names!(FolderToMka.chapter_names(prepared))?
		naming = ask_naming!(prepared)?
		entry = ask_entry!(naming.folder)?

		source = entry.join("source")
		source.create_all!()?
		# The NAS library skips folders marked like this, so it lists only the
		# working copy.
		source.join(".ignore").write_bytes!([])?
		mka = source.join("${naming.file_stem}.mka")
		# A half-made entry would block the next attempt.
		match FolderToMka.write!(prepared, { output: mka, title: naming.title, language: naming.language, chapter_names, cover }) {
			Ok({}) => {}
			Err(err) => {
				entry.delete_all!()?
				return Err(err)
			}
		}
		# A failed encode keeps the entry: the source is the slow part to make.
		m4a = entry.join("${naming.file_stem}.m4a")
		Aac.encode!({ input: mka, output: m4a, bitrate: naming.bitrate, cover: True }).map_err(|err| EncodeFailed(mka, m4a, naming.bitrate, err))?
		Stdout.line!("Created ${entry.display()}")
	}

	## Packs the `format` files in `folder` into a new library entry, asking for
	## everything else.
	run! : [Flac, Mp3], { folder : Path, cover : [Given(Path), Search] } => Try({}, _)
	run! = |format, input|
		match input.cover {
			Given(path) => {
				# Before reading the files, so a typo shows right away.
				cover = Cover.from_path!(path)?
				add!(FolderToMka.prepare!(format, input.folder)?, cover)
			}
			Search => {
				prepared = FolderToMka.prepare!(format, input.folder)?
				with_found_cover!(prepared, |path| add!(prepared, Cover.from_path!(path)?))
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
			other => FolderToMka.describe_error(other)
		}
}
