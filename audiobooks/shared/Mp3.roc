import pf.Cmd
import pf.Duration
import pf.OsStr
import Tracks

Mp3 :: {}.{

	## MPEG-1 Layer III, which covers rates from 32 kHz, has 1152 samples per
	## frame; the low-rate MPEG-2 and 2.5 have 576.
	samples_per_frame : U64 -> U64
	samples_per_frame = |sample_rate| if sample_rate >= 32_000 1152 else 576

	## An empty or blank value counts as missing.
	value_of : List(Str), Str -> Try(Str, [NotFound])
	value_of = |lines, key|
		lines
			.keep_oks(|line| Str.drop_prefix_caseless_ascii(line, "${key}="))
			.map(Str.trim)
			.drop_if(Str.is_empty)
			.first()
			.map_err(|_| NotFound)

	number_of : List(Str), Str -> Try(U64, [NotFound])
	number_of = |lines, key| U64.from_str(value_of(lines, key)?).map_err(|_| NotFound)

	## Parses ffprobe's `key=value` lines. The duration counts whole frames,
	## since that is what each file contributes to the merged stream; the
	## duration ffprobe reports leaves out the encoder's padding, so chapter
	## marks would drift.
	parse_probe : Str, Str -> Try({ path : Str, duration : Duration, sample_rate : U64, channels : U64, title : Try(Str, [NotFound]), album : Try(Str, [NotFound]), album_artist : Try(Str, [NotFound]) }, [NotMp3(Str, Str), UnexpectedFfprobeOutput(Str, Str)])
	parse_probe = |path, output| {
		lines = output.split_on("\n")
		codec = value_of(lines, "codec_name") ?? "no audio"
		if codec != "mp3" {
			return Err(NotMp3(path, codec))
		}
		match (number_of(lines, "sample_rate"), number_of(lines, "channels"), number_of(lines, "nb_read_packets")) {
			(Ok(sample_rate), Ok(channels), Ok(frames)) if sample_rate > 0 =>
				Ok({
					path,
					duration: Tracks.samples_to_duration(frames * samples_per_frame(sample_rate), sample_rate),
					sample_rate,
					channels,
					title: value_of(lines, "TAG:title"),
					album: value_of(lines, "TAG:album"),
					album_artist: value_of(lines, "TAG:album_artist"),
				})
			_ => Err(UnexpectedFfprobeOutput(path, output))
		}
	}

	info! : Str => Try({ path : Str, duration : Duration, sample_rate : U64, channels : U64, title : Try(Str, [NotFound]), album : Try(Str, [NotFound]), album_artist : Try(Str, [NotFound]) }, _)
	info! = |path| {
		output = Cmd.new("ffprobe")
			.args(["-v", "error", "-select_streams", "a:0", "-count_packets"])
			.args(["-show_entries", "stream=codec_name,sample_rate,channels,nb_read_packets:format_tags=title,album,album_artist"])
			.args(["-of", "default=noprint_wrappers=1"])
			.arg(OsStr.from_str(path))
			.capture!()?
		parse_probe(path, output)
	}

	## The merged stream is not decoded, so its one track header has to fit
	## all files.
	check_channels : List({ channels : U64, .. }) -> Try({}, [MixedChannels(List(U64))])
	check_channels = |infos| {
		channels = infos.map(|info| info.channels)
		match channels {
			[first, ..] if channels.all(|count| count == first) => Ok({})
			_ => Err(MixedChannels(channels))
		}
	}

	infos! : List(Str) => Try(List({ path : Str, duration : Duration, sample_rate : U64, title : Try(Str, [NotFound]), album : Try(Str, [NotFound]), album_artist : Try(Str, [NotFound]) }), _)
	infos! = |files| {
		infos = files.map_try!(info!)?
		Tracks.check_sample_rates(infos)?
		check_channels(infos)?
		Ok(infos.map(|info| { path: info.path, duration: info.duration, sample_rate: info.sample_rate, title: info.title, album: info.album, album_artist: info.album_artist }))
	}

	describe_error : _ -> Try(Str, [Unknown])
	describe_error = |err|
		match err {
			NotMp3(path, codec) => Ok("'${path}' is not an MP3 despite its extension (found: ${codec}).")
			MixedChannels(channels) => Ok("The files mix mono and stereo (channels: ${Str.inspect(channels)}); they can't be joined without re-encoding.")
			_ => Err(Unknown)
		}
}

expect {
	output = "codec_name=mp3\nsample_rate=44100\nchannels=2\nnb_read_packets=1225\nTAG:title=A = B \nTAG:album=\n"
	Mp3.parse_probe("/a.mp3", output) == Ok({ path: "/a.mp3", duration: Duration.seconds(32), sample_rate: 44100, channels: 2, title: Ok("A = B"), album: Err(NotFound), album_artist: Err(NotFound) })
}

# Low-rate files have half as many samples per frame.
expect Mp3.parse_probe("/a.mp3", "codec_name=mp3\nsample_rate=22050\nchannels=2\nnb_read_packets=1225").map_ok(|info| info.duration) == Ok(Duration.seconds(32))
expect Mp3.parse_probe("/a.mp3", "codec_name=aac\nsample_rate=44100") == Err(NotMp3("/a.mp3", "aac"))
expect Mp3.parse_probe("/a.mp3", "") == Err(NotMp3("/a.mp3", "no audio"))
expect Mp3.check_channels([{ channels: 1 }, { channels: 2 }]) == Err(MixedChannels([1, 2]))
