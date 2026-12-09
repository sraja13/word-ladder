open OUnit2
open Word_ladder

let env : Api.env =
  {
    full = Dictionary.of_words [ "cold"; "cord"; "card"; "ward"; "warm" ];
    common = Dictionary.of_words [ "cold"; "warm" ];
  }

let rng = Random.State.make [| 0 |]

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

let member (name : string) (json : Yojson.Safe.t) : Yojson.Safe.t =
  match json with
  | `Assoc fields -> (
      match List.assoc_opt name fields with
      | Some value -> value
      | None -> assert_failure ("no field " ^ name))
  | _ -> assert_failure "not an object"

let has_field (name : string) (json : Yojson.Safe.t) : bool =
  match json with `Assoc fields -> List.mem_assoc name fields | _ -> false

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
    (* Unknown difficulties and modes are rejected. *)
    ( "bad difficulty" >:: fun _ ->
      assert_equal ~printer:Fun.id "unknown difficulty \"Impossible\""
        (error Api.New_game (`Assoc [ ("difficulty", `String "Impossible") ]))
    );
    ( "bad mode" >:: fun _ ->
      let request =
        `Assoc [ ("difficulty", `String "Easy"); ("mode", `String "Locked") ]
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
  run_test_tt_main ("api" >::: route_tests @ response_tests @ error_tests)
