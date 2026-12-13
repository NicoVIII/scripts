import pf.Cmd
import pf.OsStr

Ffprobe :: {}.{

	## Runs ffprobe for `entries` (its `-show_entries` syntax) of the streams
	## `select` picks, with `extra` options, and returns `key=value` lines.
	show! : { path : Str, select : Str, entries : Str, extra : List(Str) } => Try(Str, _)
	show! = |spec|
		Cmd.new("ffprobe")
			.args(["-v", "error", "-select_streams", spec.select, "-show_entries", spec.entries, "-of", "default=noprint_wrappers=1"].map(OsStr.from_str))
			.args(spec.extra.map(OsStr.from_str))
			.arg(OsStr.from_str(spec.path))
			.capture!()

	## An empty or blank value counts as missing.
	value : Str, Str -> Try(Str, [NotFound])
	value = |output, key|
		output
			.split_on("\n")
			.keep_oks(|line| Str.drop_prefix_caseless_ascii(line, "${key}="))
			.map(Str.trim)
			.drop_if(Str.is_empty)
			.first()
			.map_err(|_| NotFound)

	number : Str, Str -> Try(U64, [NotFound])
	number = |output, key| U64.from_str(value(output, key)?).map_err(|_| NotFound)
}

expect Ffprobe.value("codec_name=mp3\nTAG:title=A = B \n", "TAG:title") == Ok("A = B")
expect Ffprobe.value("TAG:title= \n", "TAG:title") == Err(NotFound)
