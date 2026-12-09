open OUnit2
open Word_ladder

let puzzle : Puzzle.t =
  {
    start = "cold";
    target = "warm";
    difficulty = Puzzle.Medium;
    optimal_steps = 4;
    lock = None;
  }

(* Printers for failed comparisons. A status is shown as its JSON, which
   spells out the solution carried by [Gave_up]. *)
let show_status (status : Game.status) : string =
  Yojson.Safe.to_string (Game.status_to_yojson status)

let show_ladder (ladder : string list) : string = String.concat " -> " ladder

(* Builds a game in any state through JSON, since [guess] needs
   [Ladder.check_step], which isn't written yet. *)
let make ?(hints = 0) (ladder : string list) (status : Game.status) : Game.t =
  let json =
    `Assoc
      [
        ("puzzle", Puzzle.to_yojson puzzle);
        ("ladder", `List (List.map (fun word -> `String word) ladder));
        ("hints_used", `Int hints);
        ("status", Game.status_to_yojson status);
      ]
  in
  match Game.of_yojson json with
  | Ok game -> game
  | Error message -> failwith message

let won_ladder = [ "cold"; "cord"; "card"; "ward"; "warm" ]

let start_tests =
  [
    (* A new game holds only the start word. *)
    ( "start" >:: fun _ ->
      let game = Game.start puzzle in
      assert_equal ~printer:show_ladder [ "cold" ] (Game.ladder game);
      assert_equal ~printer:show_status Game.In_progress (Game.status game);
      assert_equal ~printer:string_of_int 0 (Game.hints_used game);
      assert_equal puzzle (Game.puzzle game) );
  ]

let undo_tests =
  [
    (* Removes the last word. *)
    ( "undo one word" >:: fun _ ->
      let game = make [ "cold"; "cord"; "card" ] Game.In_progress in
      assert_equal ~printer:show_ladder [ "cold"; "cord" ]
        (Game.ladder (Game.undo game)) );
    (* Never removes the start word. *)
    ( "undo at start" >:: fun _ ->
      let game = Game.start puzzle in
      assert_equal ~printer:show_ladder [ "cold" ]
        (Game.ladder (Game.undo game)) );
    (* Finished games can't be undone. *)
    ( "undo after winning" >:: fun _ ->
      let game = make won_ladder Game.Won in
      assert_equal ~printer:show_ladder won_ladder
        (Game.ladder (Game.undo game)) );
  ]

let guess_tests =
  [
    (* Guessing after the game ends changes nothing. *)
    ( "guess after winning" >:: fun _ ->
      let game = make won_ladder Game.Won in
      let dict = Dictionary.of_words [ "worm" ] in
      assert_equal (Ok game) (Game.guess dict game "worm") );
  ]

let finished_tests =
  let dict = Dictionary.of_words [] in
  [
    (* No hints once the game is over. *)
    ( "hint after winning" >:: fun _ ->
      assert_equal None (Game.hint dict (make won_ladder Game.Won)) );
    (* Giving up twice keeps the first solution. *)
    ( "give up after giving up" >:: fun _ ->
      let game = make [ "cold" ] (Game.Gave_up won_ladder) in
      assert_equal game (Game.give_up dict game) );
    (* Can't give up a won game. *)
    ( "give up after winning" >:: fun _ ->
      let game = make won_ladder Game.Won in
      assert_equal ~printer:show_status Game.Won
        (Game.status (Game.give_up dict game)) );
  ]

let score_tests =
  [
    (* Unfinished and abandoned games score 0. *)
    ( "score not won" >:: fun _ ->
      assert_equal ~printer:string_of_int 0 (Game.score (Game.start puzzle));
      assert_equal ~printer:string_of_int 0
        (Game.score (make [ "cold" ] (Game.Gave_up won_ladder))) );
    (* An optimal win is 100. *)
    ( "score optimal" >:: fun _ ->
      assert_equal ~printer:string_of_int 100
        (Game.score (make won_ladder Game.Won)) );
    (* Each extra step costs 10. *)
    ( "score extra steps" >:: fun _ ->
      let ladder = [ "cold"; "cord"; "word"; "card"; "ward"; "warm" ] in
      assert_equal ~printer:string_of_int 90
        (Game.score (make ladder Game.Won)) );
    (* Each hint costs 15. *)
    ( "score hints" >:: fun _ ->
      assert_equal ~printer:string_of_int 70
        (Game.score (make ~hints:2 won_ladder Game.Won)) );
    (* Never below 10. *)
    ( "score minimum" >:: fun _ ->
      assert_equal ~printer:string_of_int 10
        (Game.score (make ~hints:9 won_ladder Game.Won)) );
  ]

let round_trip (game : Game.t) : unit =
  assert_equal (Ok game) (Game.of_yojson (Game.to_yojson game))

let json_tests =
  [
    (* Games survive the trip to the browser and back. *)
    ("json new game" >:: fun _ -> round_trip (Game.start puzzle));
    ( "json gave up" >:: fun _ ->
      round_trip (make ~hints:1 [ "cold"; "cord" ] (Game.Gave_up won_ladder)) );
    (* Bad JSON is an error, not an exception. *)
    ( "json invalid" >:: fun _ ->
      assert_bool "accepted a string"
        (Result.is_error (Game.of_yojson (`String "cold"))) );
  ]

let () =
  run_test_tt_main
    ("game"
    >::: start_tests @ undo_tests @ guess_tests @ finished_tests @ score_tests
    @ json_tests)
