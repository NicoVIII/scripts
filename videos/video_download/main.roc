## Download videos with yt-dlp into the current folder in the best quality with
## subtitles. Episodes are named for Jellyfin with TMDB metadata; which TMDB
## show a series is gets asked once and remembered.
##
## Usage: video_download.sh <url>...
app [main!] {
	pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst",
	shared: "../../audiobooks/shared/main.roc",
}

import pf.Env
import pf.OsStr
import pf.Path
import pf.Stderr
import pf.Stdout
import shared.Prompt
import Naming
import Settings
import Tmdb
import YtDlp

show_option : Tmdb.ShowInfo -> { label : Str, detail : Str, value : [Picked(Settings.Show), Search(Str)] }
show_option = |show| { label: show.name, detail: "${show.year}  https://www.themoviedb.org/tv/${show.id.to_str()}", value: Picked(Tmdb(show.id)) }

ask_show! : Str, Str, Str => Try(Settings.Show, _)
ask_show! = |api_key, series, search| {
	found = Tmdb.search!(api_key, search)?.take_first(9)
	options = found.map(show_option).append({ label: "not on TMDB", detail: "keep the site's names", value: Picked(NotOnTmdb) })
	answer = Prompt.choose!(
		"\nTMDB results for '${search}'. Which one is the series '${series}'",
		options,
		"enter another name to search for",
		|text| Prompt.non_empty(text).map_ok(|name| Search(name)),
	)?
	match answer {
		Picked(show) => Ok(show)
		Search(name) => ask_show!(api_key, series, name)
	}
}

## Remembered or asked for.
find_show! : Str => Try([Found({ info : Tmdb.ShowInfo, episodes : List(Tmdb.Episode) }), NotOnTmdb], _)
find_show! = |series| {
	settings = Settings.load!()?
	show = match Settings.find(settings, series) {
		Ok(known) => known
		Err(NotFound) => {
			picked = ask_show!(settings.api_key, series, series)?
			Settings.save!(series, picked)?
			picked
		}
	}
	match show {
		Tmdb(id) => Ok(Found(Tmdb.show!(settings.api_key, id)?))
		NotOnTmdb => Ok(NotOnTmdb)
	}
}

name_episode! : Naming.Video, [Found({ info : Tmdb.ShowInfo, episodes : List(Tmdb.Episode) }), NotOnTmdb] => Try(Naming.Target, _)
name_episode! = |video, show|
	match show {
		NotOnTmdb => Ok(Naming.site_target(video))
		Found({ info, episodes }) =>
			match Naming.find_episode(episodes, video) {
				Ok(episode) => {
					target = Naming.tmdb_target(info, episode)
					Stdout.line!("'${video.title}' is ${target.stem} '${episode.title}'")?
					Ok(target)
				}
				Err(NoMatch) => {
					target = Naming.site_target(video)
					Stderr.line!("Warning: TMDB has no episode of ${info.name} matching '${video.title}' (${video.date}), so it keeps the site's name.")?
					Ok(target)
				}
			}
	}

## Skips a video that is already there, so a series can be continued.
download_missing! : { info_dir : Path, part_dir : Str, target : Naming.Target } => Try({}, _)
download_missing! = |spec| {
	file = if (Str.is_empty(spec.target.folder)) "${spec.target.stem}.mkv" else "${spec.target.folder}/${spec.target.stem}.mkv"
	if Path.unix(file).exists!()? {
		Stdout.line!("Already there: ${file}")
	} else {
		YtDlp.download!(spec)?
		Stdout.line!("Created ${file}")
	}
}

download_all! : List(Str), Path, Path => Try({}, _)
download_all! = |pages, info_dir, part_dir| {
	part_dir_name = part_dir.to_str()?
	# Usually all pages are of one series; its episodes are fetched only once.
	var $shows = []
	var $failed = []
	for page in pages {
		match YtDlp.video!(page, info_dir) {
			Ok(video) => {
				target = if video.numbers.is_ok() {
					shows = $shows
					show = match shows.find_first(|known| known.series == video.series) {
						Ok(known) => known.show
						Err(NotFound) => {
							fetched = find_show!(video.series)?
							$shows = shows.append({ series: video.series, show: fetched })
							fetched
						}
					}
					name_episode!(video, show)?
				} else {
					Naming.site_target(video)
				}
				match download_missing!({ info_dir, part_dir: part_dir_name, target }) {
					Ok({}) => {}
					Err(BadExitStatus(_)) => {
						$failed = $failed.append(page)
					}
					Err(err) => return Err(err)
				}
			}
			# One video that isn't available shouldn't hold up the others.
			Err(BadExitStatus(_)) => {
				$failed = $failed.append(page)
			}
			Err(err) => return Err(err)
		}
	}
	if $failed.is_empty() Ok({}) else Err(Failed($failed))
}

run! : List(OsStr) => Try({}, _)
run! = |args| {
	urls = args.map_try(|arg| arg.to_str_try())?
	if urls.is_empty() {
		return Err(Usage)
	}
	var $pages = []
	for url in urls {
		$pages = $pages.concat(YtDlp.list_pages!(url)?)
	}
	part_dir = Env.cwd!()?.join(".video_download")
	info_dir = Env.create_temp_dir!()?
	result = download_all!($pages, info_dir, part_dir)
	info_dir.delete_all!()?
	# Not empty means an unfinished download, which the next run continues.
	_ = part_dir.delete_empty!()
	result
}

describe_error : _ -> Str
describe_error = |err|
	match err {
		Usage => "Usage: video_download.sh <url>..."
		Failed(pages) => "Failed:\n${Str.join_with(pages, "\n")}"
		BadExitStatus(_) => "yt-dlp failed."
		other => Settings.describe_error(other) ?? (Tmdb.describe_error(other) ?? (YtDlp.describe_error(other) ?? Str.inspect(other)))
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
