import pf.Cmd
import pf.Duration
import pf.Path
import Extension

## The per-chapter audio files of a book, whatever their format.
Tracks :: {}.{

	## The media tools and the ffmpeg concat list need text paths, so non-UTF-8 paths
	## are rejected up front instead of being mangled.
	path_str : Path -> Try(Str, [NonUtf8Path(Path)])
	path_str = |path|
		match path.to_str() {
			Ok(str) => Ok(str)
			Err(InvalidStr(_)) => Err(NonUtf8Path(path))
		}

	## `sort -V` puts "2.flac" before "10.flac", like merge_flac.sh did.
	version_sort! : List(Str) => Try(List(Str), _)
	version_sort! = |names| {
		input = Str.to_utf8(Str.join_with(names.map(|name| "${name}\u(0)"), ""))
		output = Cmd.new("sort").args(["-V", "-z"]).stdin(Bytes(input)).run!()?.require_success()?
		sorted = output.stdout_utf8()?
		Ok(sorted.split_on("\u(0)").drop_if(Str.is_empty))
	}

	## The files with extension `ext` directly in `folder`, in chapter order.
	files! : Path, Str => Try(List(Str), _)
	files! = |folder, ext| {
		tracks = folder.list!()?.keep_if(|path| Extension.matches(path, ext)).map_try(path_str)?
		if tracks.is_empty() {
			Err(NoTracks(folder, ext))
		} else {
			version_sort!(tracks)
		}
	}

	## Split into whole seconds and remainder so long high-rate files can't
	## overflow U64 nanoseconds.
	samples_to_duration : U64, U64 -> Duration
	samples_to_duration = |samples, sample_rate|
		Duration.nanos((samples // sample_rate) * 1_000_000_000 + (samples % sample_rate) * 1_000_000_000 // sample_rate)

	## The concat demuxer assumes all files share one stream layout.
	check_sample_rates : List({ sample_rate : U64, .. }) -> Try({}, [MixedSampleRates(List(U64))])
	check_sample_rates = |infos| {
		rates = infos.map(|info| info.sample_rate)
		match rates {
			[first, ..] if rates.all(|rate| rate == first) => Ok({})
			_ => Err(MixedSampleRates(rates))
		}
	}
}

expect Tracks.check_sample_rates([{ sample_rate: 44100 }, { sample_rate: 48000 }]) == Err(MixedSampleRates([44100, 48000]))
