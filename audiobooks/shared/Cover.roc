import pf.Cmd
import pf.OsStr
import pf.Path
import Extension
import Ffprobe

Cover :: {}.{
	## Validates the cover up front, before any slow work.
	from_path! : Path => Try({ path : Path, mime_type : Str, attachment_name : Str }, _)
	from_path! = |path| {
		if !path.is_file!()? {
			return Err(CoverNotFound(path))
		}
		# Matroska players look for an attachment literally named cover.<ext>.
		if Extension.matches(path, "jpg") or Extension.matches(path, "jpeg") {
			Ok({ path, mime_type: "image/jpeg", attachment_name: "cover.jpg" })
		} else if Extension.matches(path, "png") {
			Ok({ path, mime_type: "image/png", attachment_name: "cover.png" })
		} else {
			Err(UnsupportedCover(path))
		}
	}

	is_image : Path -> Bool
	is_image = |path| ["jpg", "jpeg", "png"].any(|ext| Extension.matches(path, ext))

	## The images directly in `folder`, biggest file first: thumbnails and
	## scans often sit side by side under names that don't tell them apart.
	in_folder! : Path => Try(List(Path), _)
	in_folder! = |folder| {
		images = folder.list!()?.keep_if(is_image)
		sized = images.map_try!(|path| path.size_in_bytes!().map_ok(|size| { path, size }))?
		Ok(sized.sort_by_reversed(|image| image.size).map(|image| image.path))
	}

	format_details : Str, U64 -> Str
	format_details = |probe, bytes| {
		size = "${(bytes // 1000).to_str()} KB"
		match (Ffprobe.number(probe, "width"), Ffprobe.number(probe, "height")) {
			(Ok(width), Ok(height)) if width > 0 and height > 0 => "${width.to_str()}x${height.to_str()}, ${size}"
			_ => "unreadable image, ${size}"
		}
	}

	## Dimensions and file size, for telling covers apart. An image ffprobe
	## can't read is labelled as such, so it can still be declined.
	details! : Path => Try(Str, _)
	details! = |path| {
		text = path.to_str().map_err(|_| NonUtf8Path(path))?
		probe = Ffprobe.show!({ path: text, select: "v:0", entries: "stream=width,height", extra: [] }) ?? ""
		Ok(format_details(probe, path.size_in_bytes!()?))
	}

	## Copies the picture embedded in `audio` into `work_dir` unchanged.
	extract! : Str, Path => Try(Path, _)
	extract! = |audio, work_dir| {
		probe = Ffprobe.show!({ path: audio, select: "v:0", entries: "stream=codec_name", extra: [] })?
		ext = match Ffprobe.value(probe, "codec_name") {
			Ok("mjpeg") => "jpg"
			Ok("png") => "png"
			_ => return Err(NoEmbeddedCover)
		}
		image = work_dir.join("cover.${ext}")
		Cmd.new("ffmpeg")
			.args(["-v", "error", "-i", audio, "-map", "0:v:0", "-c", "copy", "-frames:v", "1", "-update", "1"].map(OsStr.from_str))
			.arg(image.to_os_str())
			.call!()?
		Ok(image)
	}
}

expect Cover.format_details("width=500\nheight=400\n", 41_900) == "500x400, 41 KB"
# What ffprobe reports for a file that only has an image's extension.
expect Cover.format_details("width=0\nheight=0\n", 2_000) == "unreadable image, 2 KB"
expect Cover.format_details("", 2_000) == "unreadable image, 2 KB"
