import pf.Cmd
import pf.Env
import pf.Path
import Naming
import Tracks

## A book's folder in the library, and what is already there.
Entry :: {}.{

	format_size : U64 -> Str
	format_size = |bytes| if bytes >= 1_000_000 "${(bytes // 1_000_000).to_str()} MB" else "${(bytes // 1000).to_str()} KB"

	## Parses a `<path>\t<bytes>\t<date>` line of `contents!`.
	format_file : Str -> Str
	format_file = |line|
		match line.split_on("\t") {
			[path, bytes, date] => "${path} (${format_size(U64.from_str(bytes) ?? 0)}, ${date})"
			_ => line
		}

	## One line per file in `entry`, with size and date.
	contents! : Path => Try(List(Str), _)
	contents! = |entry| {
		output = Cmd.new("find")
			.arg(entry.to_os_str())
			.args(["-type", "f", "!", "-name", ".ignore", "-printf", "%P\t%s\t%TY-%Tm-%Td\n"])
			.capture!()?
		Ok(Tracks.version_sort!(output.split_on("\n").drop_if(Str.is_empty))?.map(format_file))
	}

	name : Path -> Str
	name = |path| path.filename().map_ok(Path.display) ?? ""

	## An entry has no folder but `source`. Anything else, like the folder of a
	## whole series that a standalone book shares its name with, holds more
	## than one book and must not be replaced by one.
	is_single_book! : Path => Try(Bool, _)
	is_single_book! = |entry| {
		if !entry.is_dir!()? {
			return Ok(False)
		}
		for child in entry.list!()? {
			if child.is_dir!()? and name(child) != "source" {
				return Ok(False)
			}
		}
		Ok(True)
	}

	## The entries next to `entry` with the same number, whatever their title
	## and padding.
	with_number! : Path, U64 => Try(List(Str), _)
	with_number! = |entry, number| {
		series = entry.parent()?
		if series.exists!()? {
			names = series.list!()?.map(name)
			Tracks.version_sort!(names.keep_if(|sibling| Naming.folder_number(sibling) == Ok(number)))
		} else {
			Ok([])
		}
	}

	status! : Path, [Numbered(U64), Unnumbered] => Try([Free, Taken({ files : List(Str), replaceable : Bool }), SameNumber(List(Str))], _)
	status! = |entry, number| {
		if entry.exists!()? {
			return Ok(Taken({ files: contents!(entry)?, replaceable: is_single_book!(entry)? }))
		}
		siblings = match number {
			Numbered(value) => with_number!(entry, value)?
			Unnumbered => []
		}
		Ok(if siblings.is_empty() Free else SameNumber(siblings))
	}

	## Moves `new` to `entry` and the old entry into `staging`, undoing that if
	## it fails halfway.
	swap! : { entry : Path, new : Path, staging : Path } => Try({}, _)
	swap! = |paths| {
		old = paths.staging.join("old")
		paths.entry.rename!(old)?
		match paths.new.rename!(paths.entry) {
			Ok({}) => Ok({})
			Err(err) =>
				match old.rename!(paths.entry) {
					Ok({}) => Err(err)
					Err(_) => Err(OldEntryStranded(paths.entry, old))
				}
		}
	}

	## Lets `build!` fill a hidden folder next to `entry`, and only once that
	## worked puts it in the place of `entry` and deletes the old one.
	replace! : Path, (Path => Try({}, _)) => Try({}, _)
	replace! = |entry, build!| {
		staging = Env.create_temp_dir_in!(entry.parent()?, ".audiobook-")?
		# The staging folder is private to the user, which the entry must not be.
		new = staging.join("new")
		result = match new.create_all!() {
			Ok({}) =>
				match build!(new) {
					Ok({}) => swap!({ entry, new, staging })
					Err(err) => Err(err)
				}
			Err(err) => Err(err)
		}
		match result {
			# The old entry is in there.
			Err(OldEntryStranded(_, _)) => result
			_ => {
				staging.delete_all!()?
				result
			}
		}
	}

	describe_error : _ -> Try(Str, [Unknown])
	describe_error = |err|
		match err {
			OldEntryStranded(entry, old) => Ok("Could not move the new entry to '${entry.display()}', nor the old one back. The old one is in '${old.display()}'.")
			_ => Err(Unknown)
		}
}

expect Entry.format_file("source/a.mka\t143312576\t2026-12-13") == "source/a.mka (143 MB, 2026-12-13)"
expect Entry.format_file("cover.jpg\t41900\t2026-12-13") == "cover.jpg (41 KB, 2026-12-13)"
