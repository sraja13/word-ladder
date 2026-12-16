(* All words, and common words for puzzles. *)
type env = { full : Dictionary.t; common : Dictionary.t }
(* One route per button. *)
type route = New_game | Guess | Hint | Undo | Give_up | Solve
type json = Yojson.Safe.t

(* Continues only on [Ok]. *)
let ( let* ) = Result.bind

(* "/api/guess" -> [Guess], unknown paths -> [None]. *)
let route_of_path (path : string) : route option =
  match path with
  | "/api/new" -> Some New_game
  | "/api/guess" -> Some Guess
  | "/api/hint" -> Some Hint
  | "/api/undo" -> Some Undo
  | "/api/give-up" -> Some Give_up
  | "/api/solve" -> Some Solve
  | _ -> None

(* Reading requests. Errors are messages the page shows. *)

(* A JSON object's field, if present. *)
let field (name : string) (request : json) : json option =
  match request with `Assoc fields -> List.assoc_opt name fields | _ -> None

(* A field that must be a string. *)
let string_field (name : string) (request : json) : (string, string) result =
  match field name request with
  | Some (`String s) -> Ok s
  | Some _ -> Error (Printf.sprintf "%S must be a string" name)
  | None -> Error (Printf.sprintf "missing %S" name)

(* Trimmed and lowercased, so " Cord" works. *)
let word_field (name : string) (request : json) : (string, string) result =
  string_field name request
  |> Result.map (fun word -> String.lowercase_ascii (String.trim word))

(* Optional. The player counts from 1, the code from 0. *)
let lock_position (request : json) : (int option, string) result =
  match field "lock_position" request with
  | None | Some `Null -> Ok None
  | Some (`Int position) when position >= 1 -> Ok (Some (position - 1))
  | Some _ -> Error "\"lock_position\" must be a whole number from 1"

(* The game the browser sent back. *)
let game_field (request : json) : (Game.t, string) result =
  match field "game" request with
  | None -> Error "missing \"game\""
  | Some game ->
      Game.of_yojson game |> Result.map_error (fun _ -> "invalid \"game\"")

(* The slider's setting, from 0 (easiest) to 1 (hardest). *)
let rating_field (request : json) : (float, string) result =
  let in_range rating = 0. <= rating && rating <= 1. in
  match field "difficulty" request with
  | Some (`Float rating) when in_range rating -> Ok rating
  | Some (`Int rating) when in_range (float_of_int rating) ->
      Ok (float_of_int rating)
  | _ -> Error "\"difficulty\" must be a number from 0 to 1"

(* "Classic" -> [Classic]. *)
let mode_of_string (name : string) : (Puzzle.mode, string) result =
  match name with
  | "Classic" -> Ok Puzzle.Classic
  | "Locked_letter" -> Ok Puzzle.Locked_letter
  | _ -> Error (Printf.sprintf "unknown mode %S" name)

(* Writing responses. *)

(* [Medium] -> "Medium". *)
let difficulty_name (difficulty : Puzzle.difficulty) : string =
  match difficulty with Easy -> "Easy" | Medium -> "Medium" | Hard -> "Hard"

(* [In_progress] -> "in_progress". *)
let status_name (status : Game.status) : string =
  match status with
  | In_progress -> "in_progress"
  | Won -> "won"
  | Gave_up _ -> "gave_up"

(* Words as a JSON list. *)
let words_json (words : string list) : json =
  `List (List.map (fun word -> `String word) words)

(* null, or the lock counting from 1. *)
let lock_json (lock : Ladder.lock option) : json =
  match lock with
  | None -> `Null
  | Some { position; letter } ->
      `Assoc
        [
          ("position", `Int (position + 1));
          ("letter", `String (String.make 1 letter));
        ]

(* Every game route's reply: what the page shows, plus the game to send back. *)
let game_response ?(extra : (string * json) list = []) (game : Game.t) : json =
  let puzzle = game.Game.puzzle in
  let solution =
    match game.Game.status with
    | Gave_up solution -> [ ("solution", words_json solution) ]
    | In_progress | Won -> []
  in
  `Assoc
    ([
       ("game", Game.to_yojson game);
       ("start", `String puzzle.start);
       ("target", `String puzzle.target);
       ("difficulty", `String (difficulty_name puzzle.difficulty));
       ("lock", lock_json puzzle.lock);
       ("optimal_steps", `Int puzzle.optimal_steps);
       ("ladder", words_json (game.Game.ladder));
       ("status", `String (status_name (game.Game.status)));
       ("hints_used", `Int (game.Game.hints_used));
       ("score", `Int (Game.score game));
     ]
    @ solution @ extra)

(* Handlers for each route. *)

(* The player's own puzzle, checked by [Puzzle.custom]. *)
let custom_puzzle (env : env) (request : json) : (Puzzle.t, string) result =
  let* start = word_field "start" request in
  let* target = word_field "target" request in
  let* lock_position = lock_position request in
  Puzzle.custom env.full ~start ~target ~lock_position

(* /api/new: random if a difficulty is given, else custom. *)
let new_game (env : env) (rng : Random.State.t) (request : json) :
    (Game.t, string) result =
  match field "difficulty" request with
  | None -> custom_puzzle env request |> Result.map Game.start
  | Some _ -> (
      let* rating = rating_field request in
      let* mode =
        match field "mode" request with
        | None -> Ok Puzzle.Classic
        | Some _ -> Result.bind (string_field "mode" request) mode_of_string
      in
      match
        Puzzle.generate ~full:env.full ~common:env.common rating mode rng
      with
      | Some puzzle -> Ok (Game.start puzzle)
      | None -> Error "couldn't make a puzzle, try again")

(* /api/guess: adds the word or says why not. *)
let guess (env : env) (request : json) : (json, string) result =
  let* game = game_field request in
  let* word = word_field "word" request in
  Game.guess env.full game word
  |> Result.map game_response
  |> Result.map_error Ladder.string_of_step_error

(* /api/hint: plays the next word or says why not. *)
let hint (env : env) (request : json) : (json, string) result =
  let* game = game_field request in
  match (Game.hint env.full game, game.Game.status) with
  | Some (game, word), _ ->
      Ok (game_response ~extra:[ ("hint", `String word) ] game)
  | None, In_progress ->
      Error
        (Printf.sprintf "No ladder from %S reaches %S. Try undoing."
           (Game.current_word game) (game.Game.puzzle).target)
  | None, (Won | Gave_up _) -> Error "the game is over"

(* /api/solve: the best ladder and its steps. *)
let solve (env : env) (request : json) : (json, string) result =
  let* puzzle = custom_puzzle env request in
  match
    Solver.best_ladder env.full ~lock:puzzle.lock puzzle.start puzzle.target
  with
  | Some ladder ->
      Ok
        (`Assoc
           [
             ("steps", `Int (List.length ladder - 1));
             ("ladder", words_json ladder);
           ])
  | None -> Error "no ladder connects these words"

(* Runs [route]'s handler. *)
let handle (env : env) (rng : Random.State.t) (route : route) (request : json) :
    (json, string) result =
  match route with
  | New_game -> new_game env rng request |> Result.map game_response
  | Guess -> guess env request
  | Hint -> hint env request
  | Undo ->
      game_field request
      |> Result.map (fun game -> game_response (Game.undo game))
  | Give_up ->
      game_field request
      |> Result.map (fun game -> game_response (Game.give_up env.full game))
  | Solve -> solve env request
