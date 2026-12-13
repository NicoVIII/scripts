## Turn a folder of per-chapter FLAC files and a cover image into a library
## entry: "<library>/<series>/<number> - <episode>/" holding the AAC working
## copy, with the chaptered source .mka in its "source/" folder. Asks for
## library folder, naming, bitrate and language interactively, which cover to use
## if none is given, and what to do about an entry that already exists.
##
## Usage: flac_to_library.sh <flac_folder> [<cover_image>]
app [main!] {
	pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst",
	shared: "../../shared/main.roc",
}

import pf.OsStr
import pf.Path
import pf.Stderr
import shared.AddToLibrary

parse_args : List(OsStr) -> Try({ folder : Path, cover : [Given(Path), Search] }, [Usage])
parse_args = |args|
	match args {
		[folder, cover] => Ok({ folder: Path.from_os_str(folder), cover: Given(Path.from_os_str(cover)) })
		[folder] => Ok({ folder: Path.from_os_str(folder), cover: Search })
		_ => Err(Usage)
	}

run! : List(OsStr) => Try({}, _)
run! = |args| AddToLibrary.run!(Flac, parse_args(args)?)

describe_error : _ -> Str
describe_error = |err|
	match err {
		Usage => "Usage: flac_to_library.sh <flac_folder> [<cover_image>]"
		PathErr(NotFound, path) => "'${path.display()}' does not exist."
		other => AddToLibrary.describe_error(other) ?? Str.inspect(other)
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
