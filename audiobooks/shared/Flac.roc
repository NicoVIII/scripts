import pf.Cmd
import pf.Duration
import pf.OsStr
import Tracks

Flac :: {}.{

	tag_value : List(Str), Str -> Try(Str, [NotFound])
	tag_value = |lines, tag|
		lines
			.keep_oks(|line| Str.drop_prefix_caseless_ascii(line, "${tag}="))
			.first()
			.map_err(|_| NotFound)

	## Sample counts give exact durations, unlike ffmpeg's rounded ones.
	info! : Str => Try({ path : Str, duration : Duration, sample_rate : U64, title : Try(Str, [NotFound]), album : Try(Str, [NotFound]), album_artist : Try(Str, [NotFound]) }, _)
	info! = |path| {
		output = Cmd.new("metaflac")
			.args(["--show-total-samples", "--show-sample-rate", "--show-tag=TITLE", "--show-tag=ALBUM", "--show-tag=ALBUMARTIST"])
			.arg(OsStr.from_str(path))
			.capture!()?
		match output.trim_end().split_on("\n") {
			[samples_str, rate_str, .. as tags] => {
				samples = U64.from_str(samples_str)?
				sample_rate = U64.from_str(rate_str)?
				Ok({
					path,
					duration: Tracks.samples_to_duration(samples, sample_rate),
					sample_rate,
					title: tag_value(tags, "TITLE"),
					album: tag_value(tags, "ALBUM"),
					album_artist: tag_value(tags, "ALBUMARTIST"),
				})
			}
			_ => Err(UnexpectedMetaflacOutput(path, output))
		}
	}

	infos! : List(Str) => Try(List({ path : Str, duration : Duration, sample_rate : U64, title : Try(Str, [NotFound]), album : Try(Str, [NotFound]), album_artist : Try(Str, [NotFound]) }), _)
	infos! = |files| {
		infos = files.map_try!(info!)?
		Tracks.check_sample_rates(infos)?
		Ok(infos)
	}
}
