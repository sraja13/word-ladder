(* The web server. Run from the project root with
   `dune exec bin/server.exe` and open http://localhost:8080. *)

open Word_ladder

(* A word list plus frequencies. *)
let load_dictionary (path : string) : Dictionary.t =
  Dictionary.load_frequencies (Dictionary.load path) "data/frequency.txt"

(* Loaded once and shared by every request. *)
let env : Api.env =
  {
    full = load_dictionary "data/words.txt";
    common = load_dictionary "data/common.txt";
  }

(* Randomness for new puzzles. *)
let rng = Random.State.make_self_init ()

(* Sends {"error": message}. *)
let error_response (status : Dream.status) (message : string) :
    Dream.response Lwt.t =
  `Assoc [ ("error", `String message) ]
  |> Yojson.Safe.to_string |> Dream.json ~status

(* Parses the request, runs [Api.handle], and sends its answer or a 400. *)
let api (request : Dream.request) : Dream.response Lwt.t =
  match Api.route_of_path (Dream.target request) with
  | None -> error_response `Not_Found "no such route"
  | Some route -> (
      let%lwt body = Dream.body request in
      match Yojson.Safe.from_string body with
      | exception Yojson.Json_error _ ->
          error_response `Bad_Request "the request isn't valid JSON"
      | json -> (
          match Api.handle env rng route json with
          | Ok response -> Dream.json (Yojson.Safe.to_string response)
          | Error message -> error_response `Bad_Request message))

(* API requests go to [api], pages come from static/. *)
let () =
  Dream.run @@ Dream.logger
  @@ Dream.router
       [
         Dream.post "/api/**" api;
         Dream.get "/" (Dream.from_filesystem "static" "index.html");
         Dream.get "/**" (Dream.static "static");
       ]
