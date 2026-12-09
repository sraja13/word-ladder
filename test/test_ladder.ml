(** Tests for the rules of a word ladder.

    The dictionaries here are built with [Dictionary.of_words] rather than
    loaded from [data/], so these tests need no data files and the word list
    stays small enough to reason about by hand. The expected error messages are
    quoted from the tables in sections 2.2 and 2.3 of the design doc. *)

open OUnit2
open Word_ladder

(* Named for what they expect, so a failure reads as the claim it broke. *)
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
         not a step. check_step reports that as Not_one_letter_apart, because
         it tests the letters before it looks for repeats; see
         "check_step: re-entering the last word" below. *)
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

(* ------------------------------------------------------------------ *)
(* string_of_step_error                                               *)
(* ------------------------------------------------------------------ *)

let assert_message expected error =
  assert_equal ~printer:(fun s -> s) expected
    (Ladder.string_of_step_error error)

let string_of_step_error_tests =
  [
    ( "string_of_step_error: not a word" >:: fun _ ->
      (* This wording is the one shown in sections 2.2 and 2.5 of the design
         doc, so it is quoted here rather than invented. *)
      assert_message {|"cald" is not a word|} (Ladder.Not_a_word "cald");
      assert_message {|"wrom" is not a word|} (Ladder.Not_a_word "wrom") );
    ( "string_of_step_error: wrong length" >:: fun _ ->
      assert_message {|"cords" must have 4 letters|}
        (Ladder.Wrong_length ("cords", 4)) );
    ( "string_of_step_error: not one letter apart" >:: fun _ ->
      assert_message {|"warm" changes more than one letter from "cord"|}
        (Ladder.Not_one_letter_apart ("warm", "cord")) );
    ( "string_of_step_error: changes the locked letter" >:: fun _ ->
      (* No position in the message: the 0 based positions OCaml uses are
         converted to the 1 based ones people read in Api and bin/solve.ml,
         and nowhere else. The design doc's row is the locked o of bond. *)
      assert_message {|"band" changes the locked letter "o"|}
        (Ladder.Changes_locked_letter ("band", { position = 1; letter = 'o' }))
    );
    ( "string_of_step_error: already used" >:: fun _ ->
      assert_message {|"cord" is already in your ladder|}
        (Ladder.Already_used "cord") );
    ( "string_of_step_error: every error has a message" >:: fun _ ->
      (* A reminder to add a case here when a constructor is added to
         step_error. *)
      List.iter
        (fun error ->
          assert_bool "empty message"
            (String.length (Ladder.string_of_step_error error) > 0))
        [
          Ladder.Not_a_word "x";
          Ladder.Wrong_length ("x", 1);
          Ladder.Not_one_letter_apart ("x", "y");
          Ladder.Changes_locked_letter ("x", { position = 0; letter = 'a' });
          Ladder.Already_used "x";
        ] );
  ]


(* ------------------------------------------------------------------ *)
(* check_step                                                         *)
(* ------------------------------------------------------------------ *)

(* Small enough to check every expectation by hand. "cald" and "zzzz" are
   deliberately absent so they can stand in for a non-word. *)
let dict =
  Dictionary.of_words
    [
      "cold"; "cord"; "card"; "ward"; "warm"; "wold"; "word"; "colds"; "cords";
      "bond"; "fond"; "ford"; "lord"; "loud"; "band"; "land"; "laud";
    ]

(* A [check_step] result as text. An error is shown as the message the
   player would see, so a failure names the rule that fired. *)
let string_of_result = function
  | Ok () -> "Ok ()"
  | Error e -> "Error: " ^ Ladder.string_of_step_error e

(* Fails unless [check_step] on [guess] gives exactly [expected]. *)
let assert_step expected ~lock ~ladder guess =
  assert_equal ~printer:string_of_result expected
    (Ladder.check_step dict ~lock ~ladder guess)

let assert_ok = assert_step (Ok ())
let assert_rejects e = assert_step (Error e)

let check_step_tests =
  [
    ( "check_step: a legal step is accepted" >:: fun _ ->
      assert_ok ~lock:None ~ladder:[ "cold" ] "cord" );
    ( "check_step: a guess that is not in the dictionary" >:: fun _ ->
      (* The design doc's row: cald is rejected as a non-word. *)
      assert_rejects (Ladder.Not_a_word "cald") ~lock:None ~ladder:[ "cold" ]
        "cald" );
    ( "check_step: the wrong length, when the guess is a word" >:: fun _ ->
      (* cords is in the dictionary, so it gets past Not_a_word and the player
         is told the real problem. The length named is the ladder's, not the
         guess's. *)
      assert_rejects
        (Ladder.Wrong_length ("cords", 4))
        ~lock:None ~ladder:[ "cold" ] "cords" );
    ( "check_step: a non-word is a non-word before it is the wrong length"
    >:: fun _ ->
      (* Pins the order of the first two rules: calds breaks both, and the
         interface promises the earlier constructor wins. *)
      assert_rejects (Ladder.Not_a_word "calds") ~lock:None ~ladder:[ "cold" ]
        "calds" );
    ( "check_step: changing more than one letter" >:: fun _ ->
      assert_rejects
        (Ladder.Not_one_letter_apart ("ward", "cord"))
        ~lock:None
        ~ladder:[ "cold"; "cord" ]
        "ward" );
    ( "check_step: the step is measured from the last word, not the first"
    >:: fun _ ->
      (* card is one letter from cord but two from cold, so accepting it
         proves the comparison uses the end of the ladder. *)
      assert_ok ~lock:None ~ladder:[ "cold"; "cord" ] "card" );
    ( "check_step: a word already in the ladder" >:: fun _ ->
      (* The design doc's row: cold is one letter from cord, so it clears every
         earlier rule and is caught as a repeat. *)
      assert_rejects (Ladder.Already_used "cold") ~lock:None
        ~ladder:[ "cold"; "cord" ] "cold" );
    ( "check_step: a repeat is caught anywhere in the ladder, not just at the \
       end"
    >:: fun _ ->
      (* card sits two words back and is one letter from ward, so it clears
         the letter rule and is caught only by the scan of the whole ladder. *)
      assert_rejects (Ladder.Already_used "card") ~lock:None
        ~ladder:[ "cold"; "cord"; "card"; "ward" ] "card" );
    ( "check_step: re-entering the last word" >:: fun _ ->
      (* Retyping the current word changes no letters, so the letter rule
         catches it before the repeat rule does. Already_used would read
         better here, but the interface fixes the order, so this test records
         what the order produces rather than what would be nicer. *)
      assert_rejects
        (Ladder.Not_one_letter_apart ("cord", "cord"))
        ~lock:None
        ~ladder:[ "cold"; "cord" ]
        "cord" );
    ( "check_step: a lock allows the words that keep its letter" >:: fun _ ->
      assert_ok ~lock:(lock 1 'o') ~ladder:[ "bond" ] "fond" );
    ( "check_step: a lock rejects the words that change its letter" >:: fun _ ->
      (* The design doc's locked row: band changes the o of bond. *)
      assert_rejects
        (Ladder.Changes_locked_letter ("band", { position = 1; letter = 'o' }))
        ~lock:(lock 1 'o') ~ladder:[ "bond" ] "band" );
    ( "check_step: the letter rule is applied before the lock rule" >:: fun _ ->
      (* laud breaks both: it is three letters from bond and loses the o. *)
      assert_rejects
        (Ladder.Not_one_letter_apart ("laud", "bond"))
        ~lock:(lock 1 'o') ~ladder:[ "bond" ] "laud" );
    ( "check_step: the lock rule is applied before the repeat rule" >:: fun _ ->
      (* band breaks both: it loses the o and is already in the ladder. *)
      assert_rejects
        (Ladder.Changes_locked_letter ("band", { position = 1; letter = 'o' }))
        ~lock:(lock 1 'o')
        ~ladder:[ "band"; "bond" ]
        "band" );
    ( "check_step: an empty ladder is a caller error, not a step error"
    >:: fun _ ->
      (* The interface requires a non-empty ladder: there is no previous word
         to measure the guess against, which is a bug in the caller rather
         than something to show the player. *)
      assert_raises
        (Invalid_argument "Ladder.check_step: the ladder must not be empty")
        (fun () -> Ladder.check_step dict ~lock:None ~ladder:[] "cold") );
  ]

(* ------------------------------------------------------------------ *)
(* is_valid                                                           *)
(* ------------------------------------------------------------------ *)

let assert_valid ?(lock = None) msg ladder =
  assert_true msg (Ladder.is_valid dict ~lock ladder)

let assert_invalid ?(lock = None) msg ladder =
  assert_false msg (Ladder.is_valid dict ~lock ladder)

let is_valid_tests =
  [
    ( "is_valid: a solved puzzle" >:: fun _ ->
      assert_valid "cold to warm"
        [ "cold"; "cord"; "card"; "ward"; "warm" ] );
    ( "is_valid: a ladder of one word" >:: fun _ ->
      assert_valid "just the start word" [ "cold" ] );
    ( "is_valid: an empty ladder" >:: fun _ ->
      (* A game always starts from the puzzle's start word, so an empty ladder
         is not a state the game can reach. *)
      assert_invalid "no words at all" [] );
    ( "is_valid: a broken step in the middle" >:: fun _ ->
      assert_invalid "warm is three letters from cord"
        [ "cold"; "cord"; "warm" ] );
    ( "is_valid: a non-word in the middle" >:: fun _ ->
      assert_invalid "cald is not a word" [ "cold"; "cald" ] );
    ( "is_valid: a word of the wrong length" >:: fun _ ->
      assert_invalid "colds has five letters" [ "cold"; "colds" ] );
    ( "is_valid: a ladder that repeats a word" >:: fun _ ->
      (* Each word is checked against everything before it, so a loop is
         rejected even though both of its steps change one letter. *)
      assert_invalid "cold twice" [ "cold"; "cord"; "cold" ] );
    ( "is_valid: a repeat of a word from earlier than the step before"
    >:: fun _ ->
      assert_invalid "cord twice" [ "cold"; "cord"; "card"; "cord" ] );
    ( "is_valid: every word has to keep the locked letter" >:: fun _ ->
      (* The design doc's locked solution for bond to loud. *)
      assert_valid ~lock:(lock 1 'o') "bond to loud with o locked"
        [ "bond"; "fond"; "ford"; "lord"; "loud" ] );
    ( "is_valid: a lock rejects a ladder that is otherwise legal" >:: fun _ ->
      (* The same pair of words, joined through band and land. Every step
         changes one letter, so this is a valid ladder without the lock and
         not one with it. This is the pruning the locked mode exists for. *)
      let through_band = [ "bond"; "band"; "land"; "laud"; "loud" ] in
      assert_valid "legal without a lock" through_band;
      assert_invalid ~lock:(lock 1 'o') "band loses the o" through_band );
    ( "is_valid: the first word is held to the lock too" >:: fun _ ->
      assert_invalid ~lock:(lock 1 'o') "band starts without the o"
        [ "band"; "bond" ] );
    ( "is_valid: the first word is not checked against the dictionary"
    >:: fun _ ->
      (* The interface defines a one word ladder as valid when it respects the
         lock, and says nothing about the dictionary, so the start word is
         taken on trust: it comes from the puzzle, which drew it from the
         dictionary already. Every later word is checked. This test is here so
         that the gap is a recorded decision rather than an oversight. *)
      assert_valid "zzzz is not a word, and is still accepted first" [ "zzzz" ];
      assert_invalid "but not in second place" [ "cold"; "zzzz" ] );
    ( "is_valid: agrees with check_step at every step" >:: fun _ ->
      (* is_valid is defined as "the game could have built this one accepted
         guess at a time", so building a ladder with check_step and asking
         is_valid after each guess must agree all the way along. *)
      let lock = lock 1 'o' in
      List.fold_left
        (fun ladder guess ->
          let accepted =
            Ladder.check_step dict ~lock ~ladder guess = Ok ()
          in
          let ladder = ladder @ [ guess ] in
          assert_equal
            ~msg:("after " ^ String.concat " " ladder)
            ~printer:string_of_bool accepted
            (Ladder.is_valid dict ~lock ladder);
          ladder)
        [ "bond" ]
        [ "fond"; "ford"; "lord"; "loud" ]
      |> ignore );
  ]


(* ------------------------------------------------------------------ *)
(* JSON conversion                                                    *)
(* ------------------------------------------------------------------ *)

(* Both types are derived in the interface, so the browser can be sent a
   structured reason a guess was refused rather than only a sentence. *)

let show_error e = Yojson.Safe.to_string (Ladder.step_error_to_yojson e)

let assert_error_round_trip e =
  match Ladder.step_error_of_yojson (Ladder.step_error_to_yojson e) with
  | Ok back -> assert_equal ~printer:show_error e back
  | Error m -> assert_failure ("could not read it back: " ^ m)

let json_tests =
  [
    ( "JSON: every step error survives a round trip" >:: fun _ ->
      (* One of each constructor, so a new one added to step_error without a
         conversion shows up here. *)
      List.iter assert_error_round_trip
        [
          Ladder.Not_a_word "cald";
          Ladder.Wrong_length ("cords", 4);
          Ladder.Not_one_letter_apart ("warm", "cord");
          Ladder.Changes_locked_letter
            ("band", { position = 1; letter = 'o' });
          Ladder.Already_used "cold";
        ] );
    ( "JSON: a lock survives a round trip" >:: fun _ ->
      (* The letter is a char, which JSON has no case of its own for. *)
      let l = { Ladder.position = 1; letter = 'o' } in
      match Ladder.lock_of_yojson (Ladder.lock_to_yojson l) with
      | Ok back ->
          assert_equal ~printer:(fun k -> Yojson.Safe.to_string (Ladder.lock_to_yojson k)) l back
      | Error m -> assert_failure ("could not read it back: " ^ m) );
    ( "JSON: nonsense is rejected rather than accepted" >:: fun _ ->
      match Ladder.step_error_of_yojson (`String "cald") with
      | Error _ -> ()
      | Ok e -> assert_failure ("read an error out of a string: " ^ show_error e)
    );
  ]

let suite =
  "Ladder"
  >::: one_letter_apart_tests @ respects_lock_tests
        @ string_of_step_error_tests @ check_step_tests @ is_valid_tests @ json_tests
let () = run_test_tt_main suite
