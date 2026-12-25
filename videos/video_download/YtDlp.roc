import pf.Cmd
import pf.OsStr
import pf.Path
import Naming

YtDlp :: {}.{

	command : List(Str) -> Cmd.Command
	command = |args| Cmd.new("yt-dlp").args(args.map(OsStr.from_str)).stderr(Inherit)

	## The pages of all videos behind `url`: one for a video, all for a series.
	list_pages! : Str => Try(List(Str), _)
	list_pages! = |url| {
		output = command(["--flat-playlist", "--print", "%(webpage_url)s", "--", url]).capture!()?
		pages = output.split_on("\n").drop_if(Str.is_empty)
		if pages.is_empty() Err(NoVideos(url)) else Ok(pages)
	}

	## One line per field, empty if it's missing.
	fields : Str
	fields = "%(id)s\n%(title)s\n%(series|)s\n%(season_number|)s\n%(episode_number|)s\n%(upload_date|)s"

	parse_video : Str -> Try(Naming.Video, [BadVideoInfo(Str)])
	parse_video = |output|
		match output.split_on("\n") {
			[id, title, series, season_text, episode_text, date, ..] => {
				numbers = match (U64.from_str(season_text), U64.from_str(episode_text)) {
					(Ok(season), Ok(episode)) => Ok({ season, episode })
					_ => Err(Missing)
				}
				Ok({ id, title, series, numbers, date })
			}
			_ => Err(BadVideoInfo(output))
		}

	## Also leaves yt-dlp's own info in `info_dir` for `download!`, so the site
	## is only asked once per video. `name` has to be unique in there. If the
	## links in it have expired by then, yt-dlp asks the site again itself.
	video! : { page : Str, info_dir : Path, name : Str } => Try({ video : Naming.Video, info_file : Path }, _)
	video! = |{ page, info_dir, name }| {
		output = command(["--no-simulate", "--skip-download", "--write-info-json", "--output", "infojson:${name}", "--print", fields])
			.arg("--paths")
			.arg(info_dir.to_os_str())
			.args(["--", page].map(OsStr.from_str))
			.capture!()?
		Ok({ video: parse_video(output)?, info_file: info_dir.join("${name}.info.json") })
	}

	## Unfinished files stay in `part_dir`, so a video in its final place is
	## always complete.
	##
	## No --format: yt-dlp's default is the best quality and already prefers
	## the main audio over the audio description.
	download! : { info_file : Path, part_dir : Str, target : Naming.Target } => Try({}, _)
	download! = |spec| {
		folder = if (Str.is_empty(spec.target.folder)) "." else spec.target.folder
		Cmd.new("yt-dlp")
			.arg("--load-info-json")
			.arg(spec.info_file.to_os_str())
			.args(
				[
					"--remux-video", "mkv",
					"--sub-langs", "all",
					"--sub-format", "vtt/best",
					"--convert-subs", "srt",
					"--embed-subs",
					"--embed-metadata",
					"--paths", "home:${folder}",
					"--paths", "temp:${spec.part_dir}",
					"--output", "${Str.replace_each(spec.target.stem, "%", "%%")}.%(ext)s",
				].map(OsStr.from_str),
			)
			.call!()
	}

	describe_error : _ -> Try(Str, [Unknown])
	describe_error = |err|
		match err {
			BadVideoInfo(output) => Ok("yt-dlp's answer has an unexpected format: ${output}")
			CmdErr(StartFailed(NotFound, _)) => Ok("yt-dlp is not installed.")
			_ => Err(Unknown)
		}
}

expect YtDlp.parse_video("a\nT\nS\n2026\n3\n20260217\n") == Ok({ id: "a", title: "T", series: "S", numbers: Ok({ season: 2026, episode: 3 }), date: "20260217" })
expect YtDlp.parse_video("a\nT\nheute\n\n\n20261221\n") == Ok({ id: "a", title: "T", series: "heute", numbers: Err(Missing), date: "20261221" })
