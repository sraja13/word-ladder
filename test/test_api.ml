(* Tests for Api: routes, response fields, guesses and error messages. *)

open OUnit2
open Word_ladder

(* A tiny dictionary: the cold -> warm ladder, with only the ends common. *)
let env : Api.env =
  {
    full = Dictionary.of_words [ "cold"; "cord"; "card"; "ward"; "warm" ];
    common = Dictionary.of_words [ "cold"; "warm" ];
  }

(* Fixed seed so random puzzles are the same every run. *)
let rng = Random.State.make [| 0 |]

(* A word list as JSON. *)
let words (list : string list) : Yojson.Safe.t =
  `List (List.map (fun word -> `String word) list)

(* A game in any state, built the way the browser would send it. *)
let game_json ?(lock = `Null) ?(hints = 0) (ladder : string list)
    (status : Yojson.Safe.t) : Yojson.Safe.t =
  `Assoc
    [
      ( "puzzle",
        `Assoc
          [
            ("start", `String "cold");
            ("target", `String "warm");
            ("difficulty", `List [ `String "Medium" ]);
            ("optimal_steps", `Int 4);
            ("lock", lock);
          ] );
      ("ladder", words ladder);
      ("hints_used", `Int hints);
      ("status", status);
    ]

(* Statuses as ppx_deriving_yojson writes them. *)
let in_progress = `List [ `String "In_progress" ]
let won = `List [ `String "Won" ]
let won_ladder = [ "cold"; "cord"; "card"; "ward"; "warm" ]

(* Sends [request] and returns the response, failing on an error. *)
let ok (route : Api.route) (request : Yojson.Safe.t) : Yojson.Safe.t =
  match Api.handle env rng route request with
  | Ok response -> response
  | Error message -> assert_failure ("unexpected error: " ^ message)

(* Sends [request] and returns the error message. *)
let error (route : Api.route) (request : Yojson.Safe.t) : string =
  match Api.handle env rng route request with
  | Ok response -> assert_failure (Yojson.Safe.to_string response)
  | Error message -> message

(* The field [name] of a JSON object, failing if it isn't there. *)
let member (name : string) (json : Yojson.Safe.t) : Yojson.Safe.t =
  match json with
  | `Assoc fields -> (
      match List.assoc_opt name fields with
      | Some value -> value
      | None -> assert_failure ("no field " ^ name))
  | _ -> assert_failure "not an object"

(* Whether a JSON object has the field [name]. *)
let has_field (name : string) (json : Yojson.Safe.t) : bool =
  match json with `Assoc fields -> List.mem_assoc name fields | _ -> false

(* assert_equal that prints JSON when it fails. *)
let assert_json (expected : Yojson.Safe.t) (actual : Yojson.Safe.t) : unit =
  assert_equal ~printer:Yojson.Safe.to_string expected actual

let route_tests =
  [
    (* Every path from the design maps to its route. *)
    ( "route_of_path known" >:: fun _ ->
      List.iter
        (fun (path, route) ->
          assert_equal ~msg:path (Some route) (Api.route_of_path path))
        [
          ("/api/new", Api.New_game);
          ("/api/guess", Api.Guess);
          ("/api/hint", Api.Hint);
          ("/api/undo", Api.Undo);
          ("/api/give-up", Api.Give_up);
          ("/api/solve", Api.Solve);
        ] );
    (* Anything else is not a route. *)
    ( "route_of_path unknown" >:: fun _ ->
      assert_equal None (Api.route_of_path "/api/win");
      assert_equal None (Api.route_of_path "/") );
  ]

let response_tests =
  [
    (* A game response has every field the page shows. *)
    ( "game response fields" >:: fun _ ->
      let response =
        ok Api.Undo
          (`Assoc [ ("game", game_json [ "cold"; "cord" ] in_progress) ])
      in
      assert_json (`String "cold") (member "start" response);
      assert_json (`String "warm") (member "target" response);
      assert_json (`String "Medium") (member "difficulty" response);
      assert_json `Null (member "lock" response);
      assert_json (`Int 4) (member "optimal_steps" response);
      assert_json (words [ "cold" ]) (member "ladder" response);
      assert_json (`String "in_progress") (member "status" response);
      assert_json (`Int 0) (member "hints_used" response);
      assert_json (`Int 0) (member "score" response);
      assert_bool "no solution" (not (has_field "solution" response)) );
    (* The game sent back is the updated one. *)
    ( "game is updated" >:: fun _ ->
      let response =
        ok Api.Undo
          (`Assoc [ ("game", game_json [ "cold"; "cord" ] in_progress) ])
      in
      assert_json (game_json [ "cold" ] in_progress) (member "game" response) );
    (* The lock is shown counting from 1. *)
    ( "lock counts from 1" >:: fun _ ->
      let lock = `Assoc [ ("position", `Int 1); ("letter", `String "o") ] in
      let response =
        ok Api.Undo
          (`Assoc [ ("game", game_json ~lock [ "cold" ] in_progress) ])
      in
      assert_json
        (`Assoc [ ("position", `Int 2); ("letter", `String "o") ])
        (member "lock" response) );
    (* A won game reports its score. *)
    ( "won game" >:: fun _ ->
      let request =
        `Assoc
          [
            ("game", game_json ~hints:1 won_ladder won);
            ("word", `String "worm");
          ]
      in
      let response = ok Api.Guess request in
      assert_json (`String "won") (member "status" response);
      assert_json (`Int 85) (member "score" response) );
    (* A gave-up game includes the solution. *)
    ( "gave up game" >:: fun _ ->
      let status = `List [ `String "Gave_up"; words won_ladder ] in
      let response =
        ok Api.Give_up (`Assoc [ ("game", game_json [ "cold" ] status) ])
      in
      assert_json (`String "gave_up") (member "status" response);
      assert_json (words won_ladder) (member "solution" response) );
  ]

(* A guess request on [game]. *)
let guess_request (game : Yojson.Safe.t) (word : string) : Yojson.Safe.t =
  `Assoc [ ("game", game); ("word", `String word) ]

(* [start] is a new game: just "cold". *)
let guess_tests =
  let start = game_json [ "cold" ] in_progress in
  [
    (* An accepted guess comes back in the ladder, lowercased. *)
    ( "guess accepted" >:: fun _ ->
      let response = ok Api.Guess (guess_request start " CORD ") in
      assert_json (words [ "cold"; "cord" ]) (member "ladder" response);
      assert_json (`String "in_progress") (member "status" response) );
    (* A rejected guess is the message the page shows. *)
    ( "guess rejected" >:: fun _ ->
      assert_equal ~printer:Fun.id "\"cald\" is not a word"
        (error Api.Guess (guess_request start "cald")) );
    (* The winning guess reports the final score. *)
    ( "guess wins" >:: fun _ ->
      let game = game_json [ "cold"; "cord"; "card"; "ward" ] in_progress in
      let response = ok Api.Guess (guess_request game "warm") in
      assert_json (`String "won") (member "status" response);
      assert_json (`Int 100) (member "score" response) );
  ]

(* Random games come from [env.common], which only has cold and warm, so a
   Medium game is cold -> warm or warm -> cold. *)
let new_game_tests =
  [
    (* A random Medium puzzle, Classic when no mode is given. *)
    ( "new random" >:: fun _ ->
      let response =
        ok Api.New_game (`Assoc [ ("difficulty", `Float 0.5) ])
      in
      assert_json (`String "Medium") (member "difficulty" response);
      assert_json (`Int 4) (member "optimal_steps" response);
      assert_json `Null (member "lock" response) );
    (* There are no 5-letter common words to make a Hard puzzle from. *)
    ( "new random fails" >:: fun _ ->
      let request =
        `Assoc [ ("difficulty", `Int 1); ("mode", `String "Classic") ]
      in
      assert_equal ~printer:Fun.id "couldn't make a puzzle, try again"
        (error Api.New_game request) );
    (* cold and warm share no letters, so no lock can work. *)
    ( "new random locked fails" >:: fun _ ->
      let request =
        `Assoc
          [
            ("difficulty", `Float 0.5); ("mode", `String "Locked_letter");
          ]
      in
      assert_equal ~printer:Fun.id "couldn't make a puzzle, try again"
        (error Api.New_game request) );
    (* A custom game. 4 steps counts as Easy. *)
    ( "new custom" >:: fun _ ->
      let request =
        `Assoc
          [
            ("start", `String "Cold");
            ("target", `String "warm");
            ("lock_position", `Null);
          ]
      in
      let response = ok Api.New_game request in
      assert_json (`String "cold") (member "start" response);
      assert_json (`String "Easy") (member "difficulty" response);
      assert_json (words [ "cold" ]) (member "ladder" response) );
    (* Puzzle.custom's errors are passed on. *)
    ( "new custom lock not shared" >:: fun _ ->
      let request =
        `Assoc
          [
            ("start", `String "cold");
            ("target", `String "warm");
            ("lock_position", `Int 2);
          ]
      in
      assert_equal ~printer:Fun.id "\"cold\" and \"warm\" don't share letter 2"
        (error Api.New_game request) );
  ]

let hint_solve_tests =
  [
    (* A hint comes back with the word it added. *)
    ( "hint" >:: fun _ ->
      let request = `Assoc [ ("game", game_json [ "cold" ] in_progress) ] in
      let response = ok Api.Hint request in
      assert_json (`String "cord") (member "hint" response);
      assert_json (words [ "cold"; "cord" ]) (member "ladder" response);
      assert_json (`Int 1) (member "hints_used" response) );
    (* A word with no neighbors can't reach the target. *)
    ( "hint unreachable" >:: fun _ ->
      let request =
        `Assoc [ ("game", game_json [ "cold"; "zzzz" ] in_progress) ]
      in
      assert_equal ~printer:Fun.id
        "No ladder from \"zzzz\" reaches \"warm\". Try undoing."
        (error Api.Hint request) );
    (* Solve gives the best ladder and its steps. *)
    ( "solve" >:: fun _ ->
      let request =
        `Assoc [ ("start", `String "cold"); ("target", `String "warm") ]
      in
      let response = ok Api.Solve request in
      assert_json (`Int 4) (member "steps" response);
      assert_json (words won_ladder) (member "ladder" response) );
    (* Solve with a lock: the first letter stays "c". *)
    ( "solve locked" >:: fun _ ->
      let request =
        `Assoc
          [
            ("start", `String "cold");
            ("target", `String "card");
            ("lock_position", `Int 1);
          ]
      in
      let response = ok Api.Solve request in
      assert_json (words [ "cold"; "cord"; "card" ]) (member "ladder" response)
    );
  ]

(* [finished] is a request with a won game. *)
let error_tests =
  let finished = `Assoc [ ("game", game_json won_ladder won) ] in
  [
    (* Game routes need a game. *)
    ( "missing game" >:: fun _ ->
      assert_equal ~printer:Fun.id "missing \"game\""
        (error Api.Undo (`Assoc []));
      assert_equal ~printer:Fun.id "missing \"game\""
        (error Api.Hint (`List [])) );
    (* The game must decode. *)
    ( "invalid game" >:: fun _ ->
      assert_equal ~printer:Fun.id "invalid \"game\""
        (error Api.Undo (`Assoc [ ("game", `String "cold") ])) );
    (* Guesses need a word. *)
    ( "missing word" >:: fun _ ->
      assert_equal ~printer:Fun.id "missing \"word\"" (error Api.Guess finished)
    );
    (* The word must be a string. *)
    ( "word not a string" >:: fun _ ->
      let request =
        `Assoc [ ("game", game_json won_ladder won); ("word", `Int 4) ]
      in
      assert_equal ~printer:Fun.id "\"word\" must be a string"
        (error Api.Guess request) );
    (* No hints after the game ends. *)
    ( "hint when over" >:: fun _ ->
      assert_equal ~printer:Fun.id "the game is over" (error Api.Hint finished)
    );
    (* Difficulties outside 0 to 1, and unknown modes, are rejected. *)
    ( "bad difficulty" >:: fun _ ->
      let message = "\"difficulty\" must be a number from 0 to 1" in
      assert_equal ~printer:Fun.id message
        (error Api.New_game (`Assoc [ ("difficulty", `String "Hard") ]));
      assert_equal ~printer:Fun.id message
        (error Api.New_game (`Assoc [ ("difficulty", `Float 1.5) ]));
      assert_equal ~printer:Fun.id message
        (error Api.New_game (`Assoc [ ("difficulty", `Int (-1)) ])) );
    ( "bad mode" >:: fun _ ->
      let request =
        `Assoc [ ("difficulty", `Int 0); ("mode", `String "Locked") ]
      in
      assert_equal ~printer:Fun.id "unknown mode \"Locked\""
        (error Api.New_game request) );
    (* Custom games need both words. *)
    ( "missing target" >:: fun _ ->
      assert_equal ~printer:Fun.id "missing \"target\""
        (error Api.New_game (`Assoc [ ("start", `String "cold") ])) );
    (* Lock positions start at 1. *)
    ( "lock position 0" >:: fun _ ->
      let request =
        `Assoc
          [
            ("start", `String "cold");
            ("target", `String "warm");
            ("lock_position", `Int 0);
          ]
      in
      assert_equal ~printer:Fun.id
        "\"lock_position\" must be a whole number from 1"
        (error Api.Solve request) );
  ]

let () =
  run_test_tt_main
    ("api"
    >::: route_tests @ response_tests @ guess_tests @ new_game_tests
         @ hint_solve_tests @ error_tests)
