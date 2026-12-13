## Pack a folder of per-chapter MP3 files and a cover image into a chaptered
## .mka. The title defaults to the ALBUM tag, else the folder name. What all
## chapter names repeat is dropped unless `--keep-chapter-names` is given. The
## audio is copied, not re-encoded.
##
## Usage: mp3_to_mka.sh [--title <title>] [--language <code>] [--keep-chapter-names] <mp3_folder> <cover_image> <output.mka>
app [main!] {
	pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst",
	shared: "../../shared/main.roc",
}

import pf.OsStr
import pf.Path
import pf.Stdout
import pf.Stderr
import shared.Chapters
import shared.Cover
import shared.FolderToMka
import shared.Mkvmerge

usage : Str
usage = "Usage: mp3_to_mka.sh [--title <title>] [--language <code>] [--keep-chapter-names] <mp3_folder> <cover_image> <output.mka>"

parse_args : List(OsStr), { title : Try(Str, [Unset]), language : Str, keep_chapter_names : Bool } -> Try({ title : Try(Str, [Unset]), language : Str, keep_chapter_names : Bool, folder : Path, cover : Path, output : Path }, _)
parse_args = |args, options|
	match args {
		[flag, value, .. as rest] if flag == OsStr.from_str("--title") => parse_args(rest, { ..options, title: Ok(value.to_str_try()?) })
		[flag, value, .. as rest] if flag == OsStr.from_str("--language") => parse_args(rest, { ..options, language: value.to_str_try()? })
		[flag, .. as rest] if flag == OsStr.from_str("--keep-chapter-names") => parse_args(rest, { ..options, keep_chapter_names: True })
		[folder, cover, output] => Ok({ title: options.title, language: options.language, keep_chapter_names: options.keep_chapter_names, folder: Path.from_os_str(folder), cover: Path.from_os_str(cover), output: Path.from_os_str(output) })
		_ => Err(Usage)
	}

run! : List(OsStr) => Try({}, _)
run! = |args| {
	parsed = parse_args(args, { title: Err(Unset), language: "", keep_chapter_names: False })?
	_ = Mkvmerge.check_language(Mkvmerge.known_languages!()?, parsed.language).map_err(|message| BadLanguage(message))?
	if parsed.output.exists!()? {
		return Err(OutputExists(parsed.output))
	}
	cover = Cover.from_path!(parsed.cover)?
	prepared = FolderToMka.prepare!(Mp3, parsed.folder)?
	title = parsed.title ?? FolderToMka.default_title(prepared)
	names = FolderToMka.chapter_names(prepared)
	chapter_names = if (parsed.keep_chapter_names) names else Chapters.clean(names)
	FolderToMka.write!(prepared, { output: parsed.output, title, language: parsed.language, chapter_names, cover })?
	Stdout.line!("Created ${parsed.output.display()}")
}

describe_error : _ -> Str
describe_error = |err|
	match err {
		Usage => usage
		BadLanguage(message) => message
		OutputExists(output) => "'${output.display()}' already exists."
		PathErr(NotFound, path) => "'${path.display()}' does not exist."
		other => FolderToMka.describe_error(other) ?? Str.inspect(other)
	}

main! : List(OsStr) => Try({}, _)
main! = |args|
	match run!(args) {
		Ok({}) => Ok({})
		Err(Interrupted) => Err(Interrupted)
		Err(err) => {
			Stderr.line!(describe_error(err))?
			Err(Exit(1))
		}
	}
