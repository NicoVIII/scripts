import pf.Duration
import pf.Path
import pf.Stderr
import Chapters
import Cover
import Ffmpeg
import Flac
import Mkvmerge
import Mp3
import Tracks
import WorkDir

## Merges a folder of per-chapter audio files and a cover into a chaptered .mka.
FolderToMka :: {}.{

	warn_missing_titles! : List({ path : Str, title : Try(Str, _), .. }) => Try({}, _)
	warn_missing_titles! = |infos| {
		for info in infos.keep_if(|info| info.title.is_err()) {
			Stderr.line!("No TITLE tag in '${info.path}', using the file name as chapter name.")?
		}
		Ok({})
	}

	filename_stem : Str -> Str
	filename_stem = |path| {
		name = Str.split_last(path, "/").map_ok(|parts| parts.after) ?? path
		Str.split_last(name, ".").map_ok(|parts| parts.before) ?? name
	}

	## Reads and validates the input, so callers can fail before slow work or
	## prompts.
	prepare! : [Flac, Mp3], Path, Path => Try(_, _)
	prepare! = |format, folder, cover_path| {
		cover = Cover.from_path!(cover_path)?
		# The concat demuxer resolves relative entries against the list file's
		# directory, which is the work dir.
		absolute = folder.absolute!()?
		infos = match format {
			Flac => Flac.infos!(Tracks.files!(absolute, "flac")?)?
			Mp3 => Mp3.infos!(Tracks.files!(absolute, "mp3")?)?
		}
		warn_missing_titles!(infos)?
		Ok({ format, folder: absolute, infos, cover })
	}

	default_title : { folder : Path, infos : List({ album : Try(Str, _), .. }), .. } -> Str
	default_title = |prepared|
		match prepared.infos.first() {
			Ok({ album: Ok(album), .. }) => album
			_ => prepared.folder.filename().map_ok(Path.display) ?? ""
		}

	## One per audio file, from its TITLE tag or else its file name.
	chapter_names : { infos : List({ path : Str, title : Try(Str, _), .. }), .. } -> List(Str)
	chapter_names = |prepared| prepared.infos.map(|info| info.title ?? filename_stem(info.path))

	concat! : [Flac, Mp3], List(Str), Path => Try(Path, _)
	concat! = |format, files, work_dir|
		match format {
			Flac => {
				audio = work_dir.join("merged.flac")
				Ffmpeg.concat!(files, work_dir, audio, [])?
				Ok(audio)
			}
			# The frames are copied, so the source copy keeps the original
			# quality. Timestamps are counted up anew, because the ones of the
			# files overlap by their encoder padding. Without a Xing header,
			# which mkvmerge would turn into a frame of silence.
			Mp3 => {
				audio = work_dir.join("merged.mp3")
				Ffmpeg.concat!(files, work_dir, audio, ["-c:a", "copy", "-bsf:a", "setts=ts=N*DURATION", "-write_xing", "0"])?
				Ok(audio)
			}
		}

	## An empty `title` or `language` leaves that field unset. `chapter_names`
	## go with the audio files in order, e.g. from `chapter_names` or
	## `Chapters.clean` of them.
	write! : {
		format : [Flac, Mp3],
		infos : List({ path : Str, title : Try(Str, _), duration : Duration, .. }),
		cover : { path : Path, mime_type : Str, attachment_name : Str },
		..
	}, { output : Path, title : Str, language : Str, chapter_names : List(Str) } => Try({}, _)
	write! = |prepared, spec|
		WorkDir.in_cwd!(
			|work_dir| {
				chapters = work_dir.join("chapters.txt")
				chapters.write_utf8!(Chapters.to_ogm(List.map2(spec.chapter_names, prepared.infos, |name, info| { title: name, duration: info.duration })))?
				audio = concat!(prepared.format, prepared.infos.map(|info| info.path), work_dir)?
				Mkvmerge.mux!({ output: spec.output, title: spec.title, language: spec.language, audio, chapters, cover: prepared.cover })
			},
		)

	describe_error : _ -> Try(Str, [Unknown])
	describe_error = |err|
		match err {
			NoTracks(folder, ext) => Ok("No .${ext} files in '${folder.display()}'.")
			CoverNotFound(cover) => Ok("Cover '${cover.display()}' is not a file.")
			UnsupportedCover(cover) => Ok("Cover '${cover.display()}' must be a .jpg, .jpeg or .png.")
			MixedSampleRates(rates) => Ok("The files have different sample rates (${Str.inspect(rates)}); they can't be concatenated.")
			NonUtf8Path(path) => Ok("Path '${path.display()}' is not valid UTF-8.")
			other => Mp3.describe_error(other)
		}
}

expect FolderToMka.filename_stem("/a/b/10 - it's.flac") == "10 - it's"
