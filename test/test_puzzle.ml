(** Tests for the parts of [Puzzle] that need no dictionary: the difficulty
    tables and the JSON conversion. [hardness], [generate] and [custom] are
    tested once [src/dictionary.ml] exists. *)

open OUnit2
open Word_ladder

let difficulties = [ Puzzle.Easy; Puzzle.Medium; Puzzle.Hard ]

(* A difficulty's name, for test names and failure messages. *)
let name = function
  | Puzzle.Easy -> "Easy"
  | Puzzle.Medium -> "Medium"
  | Puzzle.Hard -> "Hard"

(* A step range as text, for failed comparisons. *)
let show_range (low, high) = Printf.sprintf "(%d, %d)" low high

(* ------------------------------------------------------------------ *)
(* word_length and step_range                                         *)
(* ------------------------------------------------------------------ *)

let table_tests =
  [
    ( "word_length: 3, 4 and 5 letters" >:: fun _ ->
      assert_equal ~msg:"Easy" ~printer:string_of_int 3
        (Puzzle.word_length Puzzle.Easy);
      assert_equal ~msg:"Medium" ~printer:string_of_int 4
        (Puzzle.word_length Puzzle.Medium);
      assert_equal ~msg:"Hard" ~printer:string_of_int 5
        (Puzzle.word_length Puzzle.Hard) );
    ( "word_length: covers the lengths in data/words.txt" >:: fun _ ->
      (* The word list holds 3 to 5 letter words, so every difficulty has to
         ask for a length that is actually in it. *)
      List.iter
        (fun d ->
          let length = Puzzle.word_length d in
          assert_bool
            (name d ^ " wants " ^ string_of_int length ^ " letters")
            (length >= 3 && length <= 5))
        difficulties );
    ( "step_range: the ranges from the design doc" >:: fun _ ->
      assert_equal ~msg:"Easy" ~printer:show_range (3, 4)
        (Puzzle.step_range Puzzle.Easy);
      assert_equal ~msg:"Medium" ~printer:show_range (4, 6)
        (Puzzle.step_range Puzzle.Medium);
      assert_equal ~msg:"Hard" ~printer:show_range (6, 9)
        (Puzzle.step_range Puzzle.Hard) );
    ( "step_range: every range is non empty" >:: fun _ ->
      (* generate collects the targets whose distance falls in this range, so
         a range with its ends the wrong way round would quietly find
         nothing. *)
      List.iter
        (fun d ->
          let low, high = Puzzle.step_range d in
          assert_bool
            (name d ^ " has range " ^ show_range (low, high))
            (low <= high && low >= 1))
        difficulties );
    ( "step_range: harder means at least as many steps" >:: fun _ ->
      let low_easy, high_easy = Puzzle.step_range Puzzle.Easy in
      let low_medium, high_medium = Puzzle.step_range Puzzle.Medium in
      let low_hard, high_hard = Puzzle.step_range Puzzle.Hard in
      assert_bool "Easy starts no later than Medium" (low_easy <= low_medium);
      assert_bool "Medium starts no later than Hard" (low_medium <= low_hard);
      assert_bool "Easy ends no later than Medium" (high_easy <= high_medium);
      assert_bool "Medium ends no later than Hard" (high_medium <= high_hard) );
    ( "step_range: the ranges touch rather than leaving gaps" >:: fun _ ->
      (* A 4 step puzzle can be Easy or Medium and a 6 step one Medium or
         Hard. The overlap is deliberate: within a range it is `hardness`,
         not the step count, that places a puzzle. *)
      let _, high_easy = Puzzle.step_range Puzzle.Easy in
      let low_medium, high_medium = Puzzle.step_range Puzzle.Medium in
      let low_hard, _ = Puzzle.step_range Puzzle.Hard in
      assert_bool "no gap between Easy and Medium" (low_medium <= high_easy);
      assert_bool "no gap between Medium and Hard" (low_hard <= high_medium) );
  ]

(* ------------------------------------------------------------------ *)
(* JSON                                                               *)
(* ------------------------------------------------------------------ *)

let show_puzzle p = Yojson.Safe.to_string (Puzzle.to_yojson p)

let assert_round_trip puzzle =
  match Puzzle.of_yojson (Puzzle.to_yojson puzzle) with
  | Ok back -> assert_equal ~printer:show_puzzle puzzle back
  | Error e -> assert_failure ("could not read it back: " ^ e)

let json_tests =
  [
    ( "JSON: a classic puzzle survives a round trip" >:: fun _ ->
      assert_round_trip
        {
          Puzzle.start = "cold";
          target = "warm";
          difficulty = Puzzle.Medium;
          optimal_steps = 4;
          lock = None;
        } );
    ( "JSON: a locked letter puzzle survives a round trip" >:: fun _ ->
      (* The lock is a nested record with a char in it, so this also checks
         Ladder's own derived conversion. *)
      assert_round_trip
        {
          Puzzle.start = "bond";
          target = "loud";
          difficulty = Puzzle.Hard;
          optimal_steps = 4;
          lock = Some { Ladder.position = 1; letter = 'o' };
        } );
    ( "JSON: every difficulty survives a round trip" >:: fun _ ->
      List.iter
        (fun d ->
          match Puzzle.difficulty_of_yojson (Puzzle.difficulty_to_yojson d) with
          | Ok back -> assert_equal ~msg:(name d) d back
          | Error e -> assert_failure (name d ^ ": " ^ e))
        difficulties );
    ( "JSON: every mode survives a round trip" >:: fun _ ->
      List.iter
        (fun m ->
          match Puzzle.mode_of_yojson (Puzzle.mode_to_yojson m) with
          | Ok back -> assert_equal m back
          | Error e -> assert_failure e)
        [ Puzzle.Classic; Puzzle.Locked_letter ] );
    ( "JSON: nonsense is rejected rather than accepted" >:: fun _ ->
      match Puzzle.of_yojson (`String "cold") with
      | Error _ -> ()
      | Ok p -> assert_failure ("read a puzzle out of a string: " ^ show_puzzle p)
    );
  ]

let suite = "Puzzle" >::: table_tests @ json_tests
let () = run_test_tt_main suite
