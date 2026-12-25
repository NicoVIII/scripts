import pf.Http
import pf.Url

## The parts of the TMDB API (https://developer.themoviedb.org/) needed to name
## episodes.
Tmdb :: {}.{

	## `air_date` is YYYY-MM-DD, or empty if TMDB has none.
	Episode : { season : U64, number : U64, title : Str, air_date : Str }

	## `year` is empty if TMDB has no first air date.
	ShowInfo : { id : U64, name : Str, year : Str }

	api : Url.Url
	api = "https://api.themoviedb.org/3"

	year_of : Str -> Str
	year_of = |date| date.split_on("-").first() ?? ""

	## TMDB uses null, an empty string and no field at all for an unknown date.
	date_or_empty : Try(Try(Str, [Null]), [Missing]) -> Str
	date_or_empty = |field|
		match field {
			Ok(Ok(date)) => date
			_ => ""
		}

	## TMDB describes a failure in the body, in place of the requested data.
	check_error : Str -> Try(Str, [TmdbError(U64, Str)])
	check_error = |body| {
		decoded : Try({ status_code : U64, status_message : Str }, _)
		decoded = Json.parse(body)
		match decoded {
			Ok(failure) => Err(TmdbError(failure.status_code, failure.status_message))
			Err(_) => Ok(body)
		}
	}

	get! : Str, List(Str), List((Str, Str)) => Try(Str, _)
	get! = |api_key, path, query| {
		url = [("api_key", api_key), ("language", "de-DE")].concat(query).fold(
			Url.append_path_segments(api, path),
			|current, (name, value)| Url.append_query_param(current, name, value),
		)
		check_error(Http.get_utf8!(url, {})?)
	}

	parse_search : Str -> Try(List(ShowInfo), _)
	parse_search = |body| {
		decoded : Try({ results : List({ id : U64, name : Str, first_air_date : Try(Try(Str, [Null]), [Missing]) }) }, _)
		decoded = Json.parse(body)
		found = decoded.map_err(|_| BadTmdbResponse)?
		Ok(found.results.map(|show| { id: show.id, name: show.name, year: year_of(date_or_empty(show.first_air_date)) }))
	}

	parse_show : Str -> Try({ info : ShowInfo, seasons : List(U64) }, _)
	parse_show = |body| {
		decoded : Try({ id : U64, name : Str, first_air_date : Try(Try(Str, [Null]), [Missing]), seasons : List({ season_number : U64 }) }, _)
		decoded = Json.parse(body)
		show = decoded.map_err(|_| BadTmdbResponse)?
		Ok({
			info: { id: show.id, name: show.name, year: year_of(date_or_empty(show.first_air_date)) },
			seasons: show.seasons.map(|season| season.season_number),
		})
	}

	parse_season : Str -> Try(List(Episode), _)
	parse_season = |body| {
		decoded : Try({ episodes : List({ season_number : U64, episode_number : U64, name : Str, air_date : Try(Try(Str, [Null]), [Missing]) }) }, _)
		decoded = Json.parse(body)
		season = decoded.map_err(|_| BadTmdbResponse)?
		Ok(season.episodes.map(|episode| { season: episode.season_number, number: episode.episode_number, title: episode.name, air_date: date_or_empty(episode.air_date) }))
	}

	search! : Str, Str => Try(List(ShowInfo), _)
	search! = |api_key, name| parse_search(get!(api_key, ["search", "tv"], [("query", name)])?)

	## The show with the episodes of all its seasons.
	show! : Str, U64 => Try({ info : ShowInfo, episodes : List(Episode) }, _)
	show! = |api_key, id| {
		show = parse_show(get!(api_key, ["tv", id.to_str()], [])?)?
		var $episodes = []
		for season in show.seasons {
			$episodes = $episodes.concat(parse_season(get!(api_key, ["tv", id.to_str(), "season", season.to_str()], [])?)?)
		}
		Ok({ info: show.info, episodes: $episodes })
	}

	describe_error : _ -> Try(Str, [Unknown])
	describe_error = |err|
		match err {
			TmdbError(7, message) => Ok("TMDB: ${message} It has to be the \"API Key\", not the \"API Read Access Token\".")
			TmdbError(_, message) => Ok("TMDB: ${message}")
			BadTmdbResponse => Ok("TMDB's answer has an unexpected format.")
			HttpErr(_) => Ok("Could not reach TMDB.")
			_ => Err(Unknown)
		}
}

expect Tmdb.parse_search("{\"page\":1,\"results\":[{\"id\":1,\"name\":\"A\",\"first_air_date\":\"2014-02-04\"},{\"id\":2,\"name\":\"B\",\"first_air_date\":\"\"},{\"id\":3,\"name\":\"C\"}]}") == Ok([{ id: 1, name: "A", year: "2014" }, { id: 2, name: "B", year: "" }, { id: 3, name: "C", year: "" }])
expect Tmdb.parse_season("{\"episodes\":[{\"season_number\":1,\"episode_number\":2,\"name\":\"A\",\"air_date\":null}]}") == Ok([{ season: 1, number: 2, title: "A", air_date: "" }])
expect Tmdb.check_error("{\"status_code\":7,\"status_message\":\"Invalid API key\",\"success\":false}") == Err(TmdbError(7, "Invalid API key"))
expect Tmdb.check_error("{\"results\":[]}") == Ok("{\"results\":[]}")
