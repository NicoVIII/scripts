import pf.Path
import shared.Config

## `~/.config/videos/download.toml`, in `Config`'s TOML subset: `tmdb_api_key` first,
## then a `["<series>"]` table per series with `tmdb`, the show's id or
## "none" for a series TMDB doesn't have.
Settings :: {}.{

	Show : [Tmdb(U64), NotOnTmdb]

	Known : { api_key : Str, series : List({ name : Str, show : Show }) }

	file! : () => Try(Path, _)
	file! = || Ok(Config.category_dir!("videos")?.join("download.toml"))

	parse_show : Str -> Try(Show, Str)
	parse_show = |value|
		if value == "\"none\"" {
			Ok(NotOnTmdb)
		} else {
			U64.from_str(value).map_ok(|id| Tmdb(id)).map_err(|_| "tmdb must be a number or \"none\", got ${value}")
		}

	parse : Str -> Try(Known, [BadLine(U64, Str)])
	parse = |content| {
		var $api_key = ""
		var $series = []
		var $table = Err(NoTable)
		var $line_nr = 0
		for line in Str.split_on(content, "\n") {
			$line_nr = $line_nr + 1
			nr = $line_nr
			table = $table
			match Config.parse_line(line).map_err(|message| BadLine(nr, message))? {
				Blank => {}
				Table(name) => {
					$table = Ok(name)
				}
				Entry(key, value) =>
					match (table, key) {
						(Err(NoTable), "tmdb_api_key") => {
							$api_key = Config.parse_string(value).map_err(|message| BadLine(nr, message))?
						}
						(Ok(name), "tmdb") => {
							show = parse_show(value).map_err(|message| BadLine(nr, message))?
							$series = $series.append({ name, show })
						}
						_ => return Err(BadLine(nr, "unexpected ${key}; tmdb_api_key belongs above all tables, tmdb into one"))
					}
			}
		}
		Ok({ api_key: $api_key, series: $series })
	}

	load! : () => Try(Known, _)
	load! = || {
		path = file!()?
		content = match path.read_utf8!() {
			Ok(text) => text
			Err(PathErr(NotFound, _)) => ""
			Err(err) => return Err(err)
		}
		known = parse(content).map_err(|BadLine(nr, message)| BadSettings(path, nr, message))?
		if Str.is_empty(known.api_key) Err(NoApiKey(path)) else Ok(known)
	}

	find : Known, Str -> Try(Show, [NotFound])
	find = |known, name| known.series.find_first(|series| series.name == name).map_ok(|series| series.show)

	render : Str, Show -> Str
	render = |name, show| {
		value = match show {
			Tmdb(id) => id.to_str()
			NotOnTmdb => "\"none\""
		}
		"\n[${Config.quote(name)}]\ntmdb = ${value}\n"
	}

	## Appends, so comments and edits in the file survive.
	save! : Str, Show => Try({}, _)
	save! = |name, show| file!()?.append_bytes!(Str.to_utf8(render(name, show)))

	describe_error : _ -> Try(Str, [Unknown])
	describe_error = |err|
		match err {
			NoApiKey(path) => Ok("No TMDB API key. Create one at https://www.themoviedb.org/settings/api and put it into the first line of ${path.display()}:\ntmdb_api_key = \"<key>\"")
			BadSettings(path, nr, message) => Ok("${path.display()}, line ${nr.to_str()}: ${message}")
			_ => Err(Unknown)
		}
}

expect Settings.parse("tmdb_api_key = \"k\"${Settings.render("Die \"A\"", Tmdb(7))}${Settings.render("B", NotOnTmdb)}") == Ok({ api_key: "k", series: [{ name: "Die \"A\"", show: Tmdb(7) }, { name: "B", show: NotOnTmdb }] })
expect Settings.parse("tmdb = 3") == Err(BadLine(1, "unexpected tmdb; tmdb_api_key belongs above all tables, tmdb into one"))
expect Settings.parse("[\"A\"]\ntmdb = x").is_err()
