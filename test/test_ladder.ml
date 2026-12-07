(** Tests for the rules of a word ladder.

    Only the two functions that need no dictionary are covered here.
    [check_step], [is_valid] and [string_of_step_error] are tested once
    [src/dictionary.ml] exists. *)

open OUnit2
open Word_ladder

let assert_true msg b = assert_bool msg b
let assert_false msg b = assert_bool msg (not b)

(* ------------------------------------------------------------------ *)
(* one_letter_apart                                                   *)
(* ------------------------------------------------------------------ *)

let one_letter_apart_tests =
  [
    ( "one_letter_apart: a legal step" >:: fun _ ->
      assert_true "cold to cord" (Ladder.one_letter_apart "cold" "cord");
      assert_true "cold to gold" (Ladder.one_letter_apart "cold" "gold");
      assert_true "cold to colt" (Ladder.one_letter_apart "cold" "colt") );
    ( "one_letter_apart: a word is not one letter from itself" >:: fun _ ->
      (* Exactly one letter has to change, so re-entering the current word is
         not a step. The player sees this as Already_used instead. *)
      assert_false "cold to cold" (Ladder.one_letter_apart "cold" "cold") );
    ( "one_letter_apart: two or more letters is not a step" >:: fun _ ->
      assert_false "cold to card" (Ladder.one_letter_apart "cold" "card");
      assert_false "cold to ward" (Ladder.one_letter_apart "cold" "ward");
      assert_false "cold to warm" (Ladder.one_letter_apart "cold" "warm") );
    ( "one_letter_apart: different lengths are never one letter apart"
    >:: fun _ ->
      (* Not even when one word is the other plus a letter: a ladder changes
         letters, it never adds or removes them. *)
      assert_false "cold to colds" (Ladder.one_letter_apart "cold" "colds");
      assert_false "colds to cold" (Ladder.one_letter_apart "colds" "cold");
      assert_false "cold to col" (Ladder.one_letter_apart "cold" "col");
      assert_false "cold to empty" (Ladder.one_letter_apart "cold" "") );
    ( "one_letter_apart: single letters and empty strings" >:: fun _ ->
      assert_true "a to b" (Ladder.one_letter_apart "a" "b");
      assert_false "a to a" (Ladder.one_letter_apart "a" "a");
      assert_false "empty to empty" (Ladder.one_letter_apart "" "") );
    ( "one_letter_apart: the changed letter can be in any position"
    >:: fun _ ->
      assert_true "first" (Ladder.one_letter_apart "cold" "bold");
      assert_true "second" (Ladder.one_letter_apart "cold" "cild");
      assert_true "third" (Ladder.one_letter_apart "cold" "coad");
      assert_true "last" (Ladder.one_letter_apart "cold" "coly") );
    ( "one_letter_apart: is symmetric" >:: fun _ ->
      (* Bfs treats edges as directed, so the neighbor function it is given
         has to be symmetric for ladders to work in both directions. *)
      let words = [ "cold"; "cord"; "card"; "ward"; "warm"; "colds"; ""; "a" ] in
      List.iter
        (fun a ->
          List.iter
            (fun b ->
              assert_equal
                ~msg:(a ^ " and " ^ b)
                ~printer:string_of_bool
                (Ladder.one_letter_apart a b)
                (Ladder.one_letter_apart b a))
            words)
        words );
    ( "one_letter_apart: compares letter by letter, not case insensitively"
    >:: fun _ ->
      (* Dictionary lowercases everything it stores, so this never comes up in
         play; the test is here to record that this function does no
         normalizing of its own. *)
      assert_true "Cold to cold" (Ladder.one_letter_apart "Cold" "cold") );
  ]

(* ------------------------------------------------------------------ *)
(* respects_lock                                                      *)
(* ------------------------------------------------------------------ *)

let lock position letter = Some { Ladder.position; letter }

let respects_lock_tests =
  [
    ( "respects_lock: no lock allows every word" >:: fun _ ->
      assert_true "a word" (Ladder.respects_lock ~lock:None "cold");
      assert_true "the empty word" (Ladder.respects_lock ~lock:None "") );
    ( "respects_lock: the locked letter has to be in the locked position"
    >:: fun _ ->
      assert_true "c locked at 0" (Ladder.respects_lock ~lock:(lock 0 'c') "cold");
      assert_false "w is not c" (Ladder.respects_lock ~lock:(lock 0 'c') "wold");
      assert_true "l locked at 2" (Ladder.respects_lock ~lock:(lock 2 'l') "cold");
      assert_false "r is not l" (Ladder.respects_lock ~lock:(lock 2 'l') "cord")
    );
    ( "respects_lock: the right letter in the wrong position does not count"
    >:: fun _ ->
      assert_false "d is at 3, not 0"
        (Ladder.respects_lock ~lock:(lock 0 'd') "cold") );
    ( "respects_lock: a word too short to have the position" >:: fun _ ->
      assert_false "position 4 of a 4 letter word"
        (Ladder.respects_lock ~lock:(lock 4 'd') "cold");
      assert_false "position 9"
        (Ladder.respects_lock ~lock:(lock 9 'd') "cold");
      assert_false "position 0 of the empty word"
        (Ladder.respects_lock ~lock:(lock 0 'c') "") );
    ( "respects_lock: the last position is in range" >:: fun _ ->
      assert_true "position 3 of a 4 letter word"
        (Ladder.respects_lock ~lock:(lock 3 'd') "cold") );
    ( "respects_lock: a negative position matches nothing" >:: fun _ ->
      assert_false "position -1"
        (Ladder.respects_lock ~lock:(lock (-1) 'c') "cold") );
  ]

let suite = "Ladder" >::: one_letter_apart_tests @ respects_lock_tests
let () = run_test_tt_main suite
