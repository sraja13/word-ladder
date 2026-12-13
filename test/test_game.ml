(* Tests for Game: starting, guessing, undo, finished games, scoring and
   JSON. *)

open OUnit2
open Word_ladder

(* The puzzle every test plays: cold -> warm in 4 steps, no lock. *)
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

(* Builds a game in any state through JSON. *)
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

(* A shortest ladder for [puzzle]. *)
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

(* Just the words in [won_ladder], so other words are "not a word". *)
let dict = Dictionary.of_words [ "cold"; "cord"; "card"; "ward"; "warm" ]

(* Plays [words] in order, failing if any is rejected. *)
let play (game : Game.t) (words : string list) : Game.t =
  List.fold_left
    (fun game word ->
      match Game.guess dict game word with
      | Ok game -> game
      | Error _ -> assert_failure ("rejected " ^ word))
    game words

(* The message for a rejected guess. *)
let rejection (game : Game.t) (word : string) : string =
  match Game.guess dict game word with
  | Ok _ -> assert_failure ("accepted " ^ word)
  | Error error -> Ladder.string_of_step_error error

(* [cord] is a game one guess in: cold -> cord. *)
let guess_tests =
  let cord = play (Game.start puzzle) [ "cord" ] in
  [
    (* A legal word is added. *)
    ( "guess accepted" >:: fun _ ->
      assert_equal ~printer:show_ladder [ "cold"; "cord" ] (Game.ladder cord);
      assert_equal ~printer:show_status Game.In_progress (Game.status cord) );
    (* Each rule gives its own message. *)
    ( "guess not a word" >:: fun _ ->
      assert_equal ~printer:Fun.id "\"cald\" is not a word"
        (rejection cord "cald") );
    (* cord -> warm changes three letters. *)
    ( "guess two letters" >:: fun _ ->
      assert_equal ~printer:Fun.id
        "\"warm\" changes more than one letter from \"cord\""
        (rejection cord "warm") );
    (* Going back to an earlier word. *)
    ( "guess used" >:: fun _ ->
      assert_equal ~printer:Fun.id "\"cold\" is already in your ladder"
        (rejection cord "cold") );
    (* A rejected guess leaves the ladder alone. *)
    ( "guess rejected keeps ladder" >:: fun _ ->
      ignore (Game.guess dict cord "cald");
      assert_equal ~printer:show_ladder [ "cold"; "cord" ] (Game.ladder cord) );
    (* Locked letter mode rejects words that change the lock. *)
    ( "guess breaks lock" >:: fun _ ->
      let lock = Some { Ladder.position = 1; letter = 'o' } in
      let game = play (Game.start { puzzle with lock }) [ "cord" ] in
      assert_equal ~printer:Fun.id "\"card\" changes the locked letter \"o\""
        (rejection game "card") );
    (* Reaching the target wins with a perfect score. *)
    ( "guess wins" >:: fun _ ->
      let game = play cord [ "card"; "ward"; "warm" ] in
      assert_equal ~printer:show_status Game.Won (Game.status game);
      assert_equal ~printer:string_of_int 100 (Game.score game) );
    (* Undo after a guess goes back one word. *)
    ( "guess then undo" >:: fun _ ->
      let game = Game.undo (play cord [ "card" ]) in
      assert_equal ~printer:show_ladder [ "cold"; "cord" ] (Game.ladder game) );
    (* Guessing after the game ends changes nothing. *)
    ( "guess after winning" >:: fun _ ->
      let game = make won_ladder Game.Won in
      assert_equal (Ok game) (Game.guess dict game "ward") );
  ]

(* Finished games never reach the solver, so an empty dictionary is enough. *)
(* With [dict], cold -> cord -> card -> ward -> warm is the only ladder. *)
let in_progress_tests =
  let unreachable = Dictionary.of_words [ "cold"; "warm" ] in
  [
    (* A hint plays the next word of the best ladder and counts it. *)
    ( "hint" >:: fun _ ->
      match Game.hint dict (Game.start puzzle) with
      | None -> assert_failure "no hint"
      | Some (game, word) ->
          assert_equal ~printer:Fun.id "cord" word;
          assert_equal ~printer:show_ladder [ "cold"; "cord" ]
            (Game.ladder game);
          assert_equal ~printer:string_of_int 1 (Game.hints_used game) );
    (* A hint onto the target wins, and the hint still costs 15. *)
    ( "hint wins" >:: fun _ ->
      let game = play (Game.start puzzle) [ "cord"; "card"; "ward" ] in
      match Game.hint dict game with
      | None -> assert_failure "no hint"
      | Some (game, _) ->
          assert_equal ~printer:show_status Game.Won (Game.status game);
          assert_equal ~printer:string_of_int 85 (Game.score game) );
    (* No hint when the target can't be reached. *)
    ( "hint unreachable" >:: fun _ ->
      assert_equal None (Game.hint unreachable (Game.start puzzle)) );
    (* Giving up shows the best ladder from the start word. *)
    ( "give up" >:: fun _ ->
      let game = Game.give_up dict (play (Game.start puzzle) [ "cord" ]) in
      assert_equal ~printer:show_status (Game.Gave_up won_ladder)
        (Game.status game) );
    (* With no ladder, the solution is empty. *)
    ( "give up unreachable" >:: fun _ ->
      let game = Game.give_up unreachable (Game.start puzzle) in
      assert_equal ~printer:show_status (Game.Gave_up []) (Game.status game) );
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
      assert_equal ~printer:string_of_int 90 (Game.score (make ladder Game.Won))
    );
    (* Each hint costs 15. *)
    ( "score hints" >:: fun _ ->
      assert_equal ~printer:string_of_int 70
        (Game.score (make ~hints:2 won_ladder Game.Won)) );
    (* Never below 10. *)
    ( "score minimum" >:: fun _ ->
      assert_equal ~printer:string_of_int 10
        (Game.score (make ~hints:9 won_ladder Game.Won)) );
  ]

(* Checks that [game] turns into JSON and back unchanged. *)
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
    >::: start_tests @ undo_tests @ guess_tests @ in_progress_tests
         @ finished_tests @ score_tests @ json_tests)
