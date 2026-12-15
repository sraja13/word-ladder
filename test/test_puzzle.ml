(** Tests for [Puzzle]: the difficulty tables, the JSON conversion, the
    [hardness] rating, [custom] validation and [generate].

    [hardness] and [custom] use fixtures small enough to reason about by hand.
    [generate] uses the real word lists in [data/], because what it promises
    is about those lists: that a start and target come from [common], that the
    solution over [full] falls in the right step range, and that the lock in
    locked letter mode actually costs the player something. A hand-built list
    could satisfy all of that and still tell us nothing about whether the
    generator finds a Hard five-letter puzzle in the real graph. *)

open OUnit2
open Word_ladder

let difficulties = [ Puzzle.Easy; Puzzle.Medium; Puzzle.Hard ]

(* A difficulty's name, for test names and failure messages. *)
let name = function
  | Puzzle.Easy -> "Easy"
  | Puzzle.Medium -> "Medium"
  | Puzzle.Hard -> "Hard"

(* The slider setting that used to be each button. *)
let rating = function
  | Puzzle.Easy -> 0.
  | Puzzle.Medium -> 0.5
  | Puzzle.Hard -> 1.

(* A mode's name, likewise. *)
let mode_name = function
  | Puzzle.Classic -> "Classic"
  | Puzzle.Locked_letter -> "Locked_letter"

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
    ( "difficulty_of_rating: thirds of the slider" >:: fun _ ->
      let check expected r =
        assert_equal ~msg:(string_of_float r) ~printer:name expected
          (Puzzle.difficulty_of_rating r)
      in
      check Puzzle.Easy 0.;
      check Puzzle.Easy 0.3;
      check Puzzle.Medium 0.34;
      check Puzzle.Medium 0.5;
      check Puzzle.Hard 0.67;
      check Puzzle.Hard 1. );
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
    ( "JSON: a difficulty or mode that is not one of them is rejected"
    >:: fun _ ->
      (* The reading half of each conversion has a failure case of its own,
         and these are what the browser would send by sending a stale or
         mistyped name. Both are read from a string, so a wrong string is the
         case to try: "Hard" is a difficulty and not a mode. *)
      (match Puzzle.difficulty_of_yojson (`String "Impossible") with
      | Error _ -> ()
      | Ok d -> assert_failure ("read a difficulty: " ^ name d));
      match Puzzle.mode_of_yojson (`String "Hard") with
      | Error _ -> ()
      | Ok m -> assert_failure ("read a mode: " ^ mode_name m) );
  ]

(* ------------------------------------------------------------------ *)
(* hardness                                                           *)
(* ------------------------------------------------------------------ *)

(* A rating is only ever compared with another rating, so these tests are
   about the shape of the function -- its range, and which way it moves when
   one measure changes -- and not about particular numbers, which the design
   doc says will be tuned by play-testing on Dec 14. A test that pinned the
   output of the current weights would fail that tuning by design. *)

let stats ?(distance = 4) ?(ladders = 1) ?(weighted_ladders = 1.0)
    ?(easiest_weight = 1.0) () : Solver.stats =
  { distance; ladders; weighted_ladders; easiest_weight }

let show_float = Printf.sprintf "%.6f"

(* The inputs the sweeps below run over: the ends and middle of each measure's
   range, plus a weighted count large enough to show the curve flattening. *)
let distances = [ 1; 3; 4; 6; 9; 12 ]
let weighted = [ 0.; 0.1; 1.; 2.1; 10.; 500. ]
let weights = [ 0.1; 0.4; 1.0 ]
let forgivenesses = [ None; Some 0.; Some (1. /. 3.); Some 1. ]

(* Every combination of the above, as a labelled rating. *)
let all_ratings () =
  List.concat_map
    (fun d ->
      List.concat_map
        (fun w ->
          List.concat_map
            (fun e ->
              List.concat_map
                (fun f ->
                  List.map
                    (fun difficulty ->
                      let s =
                        stats ~distance:d ~weighted_ladders:w
                          ~easiest_weight:e ()
                      in
                      ( Printf.sprintf
                          "%s distance=%d weighted=%g easiest=%g forgiveness=%s"
                          (name difficulty) d w e
                          (match f with
                          | None -> "none"
                          | Some f -> show_float f),
                        Puzzle.hardness difficulty s ~forgiveness:f ))
                    difficulties)
                forgivenesses)
            weights)
        weighted)
    distances

(* Checks that [rate] moves the right way when one measure changes, over
   every combination of the others. [harder] and [easier] are two values of
   that measure, the first the one that should rate higher. *)
let assert_harder ~msg ~harder ~easier =
  assert_bool
    (Printf.sprintf "%s: %s is not above %s" msg (show_float harder)
       (show_float easier))
    (harder > easier)

let hardness_tests =
  [
    ( "hardness: always in [0, 1]" >:: fun _ ->
      (* The weights sum to 1 and every part is clamped into [0, 1], so no
         dictionary and no custom puzzle can push a rating off the scale the
         generator compares on. *)
      List.iter
        (fun (label, rating) ->
          assert_bool
            (label ^ " rated " ^ show_float rating ^ ", outside [0, 1]")
            (rating >= 0. && rating <= 1.))
        (all_ratings ()) );
    ( "hardness: the extremes are exactly 0 and 1" >:: fun _ ->
      (* Worth pinning: it is what makes a setting of 0 or 1 in generate
         mean "the easiest" and "the hardest". *)
      let low, high = Puzzle.step_range Puzzle.Medium in
      assert_equal ~msg:"hardest possible" ~cmp:(fun a b -> Float.abs (a -. b) <= 1e-12)
        ~printer:show_float 1.0
        (Puzzle.hardness Puzzle.Medium
           (stats ~distance:high ~weighted_ladders:0. ~easiest_weight:0. ())
           ~forgiveness:(Some 0.));
      assert_bool "easiest possible is near 0"
        (Puzzle.hardness Puzzle.Medium
           (stats ~distance:low ~weighted_ladders:1e9 ~easiest_weight:1. ())
           ~forgiveness:(Some 1.)
        < 1e-6) );
    ( "hardness: fewer weighted ladders is harder" >:: fun _ ->
      List.iter
        (fun difficulty ->
          List.iter
            (fun forgiveness ->
              assert_harder
                ~msg:(name difficulty ^ " on weighted ladders")
                ~harder:
                  (Puzzle.hardness difficulty
                     (stats ~weighted_ladders:1. ())
                     ~forgiveness)
                ~easier:
                  (Puzzle.hardness difficulty
                     (stats ~weighted_ladders:4. ())
                     ~forgiveness))
            forgivenesses)
        difficulties );
    ( "hardness: a rarer easiest ladder is harder" >:: fun _ ->
      List.iter
        (fun difficulty ->
          List.iter
            (fun forgiveness ->
              assert_harder
                ~msg:(name difficulty ^ " on easiest weight")
                ~harder:
                  (Puzzle.hardness difficulty
                     (stats ~easiest_weight:0.1 ())
                     ~forgiveness)
                ~easier:
                  (Puzzle.hardness difficulty
                     (stats ~easiest_weight:1.0 ())
                     ~forgiveness))
            forgivenesses)
        difficulties );
    ( "hardness: less forgiving is harder" >:: fun _ ->
      List.iter
        (fun difficulty ->
          assert_harder
            ~msg:(name difficulty ^ " on forgiveness")
            ~harder:(Puzzle.hardness difficulty (stats ()) ~forgiveness:(Some 0.2))
            ~easier:(Puzzle.hardness difficulty (stats ()) ~forgiveness:(Some 0.9)))
        difficulties );
    ( "hardness: more steps within the band is harder" >:: fun _ ->
      List.iter
        (fun difficulty ->
          let low, high = Puzzle.step_range difficulty in
          List.iter
            (fun forgiveness ->
              assert_harder
                ~msg:(name difficulty ^ " on step count")
                ~harder:
                  (Puzzle.hardness difficulty (stats ~distance:high ())
                     ~forgiveness)
                ~easier:
                  (Puzzle.hardness difficulty (stats ~distance:low ())
                     ~forgiveness))
            forgivenesses)
        difficulties );
    ( "hardness: steps outside the band do not push the rating off the scale"
    >:: fun _ ->
      (* custom puzzles are rated too, and their step count obeys no band. A
         puzzle miles past the top of the band rates the same as one at the
         top, rather than running away with the sum. *)
      List.iter
        (fun difficulty ->
          let low, high = Puzzle.step_range difficulty in
          List.iter
            (fun forgiveness ->
              let rate distance =
                Puzzle.hardness difficulty (stats ~distance ()) ~forgiveness
              in
              assert_equal
                ~msg:(name difficulty ^ ": far past the band is capped")
                ~cmp:(fun a b -> Float.abs (a -. b) <= 1e-12)
                ~printer:show_float (rate high) (rate (high + 50));
              assert_equal
                ~msg:(name difficulty ^ ": far below the band is floored")
                ~cmp:(fun a b -> Float.abs (a -. b) <= 1e-12)
                ~printer:show_float (rate low) (rate 0))
            forgivenesses)
        difficulties );
    ( "hardness: an unrated candidate sits between the two it could have been"
    >:: fun _ ->
      (* What leaving forgiveness out has to mean. The generator compares
         rated and unrated candidates against each other, so an unrated one
         must not be rated as though it were the most forgiving puzzle
         possible; it must land inside the range the measure could have put
         it in. This is the property the renormalisation exists for. *)
      List.iter
        (fun difficulty ->
          List.iter
            (fun (label, s) ->
              let left_out = Puzzle.hardness difficulty s ~forgiveness:None in
              let most = Puzzle.hardness difficulty s ~forgiveness:(Some 0.) in
              let least = Puzzle.hardness difficulty s ~forgiveness:(Some 1.) in
              assert_bool
                (Printf.sprintf "%s %s: %s is not within [%s, %s]"
                   (name difficulty) label (show_float left_out)
                   (show_float least) (show_float most))
                (left_out >= least && left_out <= most))
            [
              ("a middling candidate", stats ());
              ( "a hard candidate",
                stats ~distance:9 ~weighted_ladders:0.1 ~easiest_weight:0.1 ()
              );
              ( "an easy candidate",
                stats ~distance:1 ~weighted_ladders:20. ~easiest_weight:1. () );
            ])
        difficulties );
    ( "hardness: leaving forgiveness out is not the same as a forgiving puzzle"
    >:: fun _ ->
      (* The other half of the property above: without the renormalisation
         these two would be equal, and every unrated candidate would look
         like the most forgiving puzzle there is. *)
      List.iter
        (fun difficulty ->
          assert_harder
            ~msg:(name difficulty ^ ": omitted against fully forgiving")
            ~harder:(Puzzle.hardness difficulty (stats ()) ~forgiveness:None)
            ~easier:
              (Puzzle.hardness difficulty (stats ()) ~forgiveness:(Some 1.)))
        difficulties );
  ]

(* ------------------------------------------------------------------ *)
(* custom                                                             *)
(* ------------------------------------------------------------------ *)

(* The graph of section 2.3 of the design doc, which holds both the cold-warm
   ladder and the bond-loud one the locked letter example uses. *)
let custom_dict =
  Dictionary.of_words
    [
      "cold"; "cord"; "card"; "ward"; "warm"; "word"; "wold"; "bond"; "fond";
      "ford"; "lord"; "loud"; "band"; "land"; "laud"; "hood";
    ]

(* A second fixture, built for one case the first cannot show: two words that
   a ladder connects only by changing the letter at position 0. bad and beg
   differ in two places, so every two-step ladder between them would go
   through bag or bed, and both are left out; what is left is the four-step
   way round through lad, led and leg, which changes the b. *)
let detour_dict = Dictionary.of_words [ "bad"; "lad"; "led"; "leg"; "beg" ]

(* A third fixture: eight words that form one path and nothing else. Every
   word is one letter from its neighbors in the list and two or more from
   every other word in it, so the only way between any two of them is along
   the chain and the distance is the gap between their positions. That is what
   lets a step count be read off this list by eye:

     felt - feet - meet - meat - mean - lean - leak - weak

   which is what the difficulty bands have to be checked against. *)
let chain_dict =
  Dictionary.of_words
    [ "felt"; "feet"; "meet"; "meat"; "mean"; "lean"; "leak"; "weak" ]

let show_custom = function
  | Ok p -> "Ok " ^ show_puzzle p
  | Error e -> "Error " ^ e

let assert_custom_error dict ~start ~target ~lock_position expected =
  assert_equal ~printer:show_custom (Error expected)
    (Puzzle.custom dict ~start ~target ~lock_position)

let custom_tests =
  [
    ( "custom: a classic puzzle, with its difficulty read off the steps"
    >:: fun _ ->
      match
        Puzzle.custom custom_dict ~start:"cold" ~target:"warm"
          ~lock_position:None
      with
      | Error e -> assert_failure ("rejected cold to warm: " ^ e)
      | Ok p ->
          assert_equal ~msg:"start" ~printer:(fun s -> s) "cold" p.start;
          assert_equal ~msg:"target" ~printer:(fun s -> s) "warm" p.target;
          assert_equal ~msg:"steps" ~printer:string_of_int 4 p.optimal_steps;
          assert_equal ~msg:"no lock" ~printer:show_custom (Ok p)
            (Ok { p with lock = None });
          (* Four steps is the top of Easy and the bottom of Medium; the
             upper bound of each range is what decides, so it is Easy. *)
          assert_equal ~msg:"difficulty" ~printer:name Puzzle.Easy p.difficulty
    );
    ( "custom: a locked puzzle keeps the start's letter at the position"
    >:: fun _ ->
      (* The design doc's own example: bond to loud without moving the o. *)
      match
        Puzzle.custom custom_dict ~start:"bond" ~target:"loud"
          ~lock_position:(Some 1)
      with
      | Error e -> assert_failure ("rejected bond to loud: " ^ e)
      | Ok p ->
          assert_equal ~msg:"lock"
            ~printer:(fun l ->
              show_custom (Ok { p with lock = l }))
            (Some { Ladder.position = 1; letter = 'o' })
            p.lock;
          assert_equal ~msg:"steps" ~printer:string_of_int 4 p.optimal_steps );
    ( "custom: the steps are the distance under the lock, not without it"
    >:: fun _ ->
      (* A lock can only make a solution longer, so this is the one number a
         classic reading would get wrong. *)
      List.iter
        (fun (start, target, lock_position) ->
          match Puzzle.custom custom_dict ~start ~target ~lock_position with
          | Error e -> assert_failure (start ^ " to " ^ target ^ ": " ^ e)
          | Ok p ->
              assert_equal
                ~msg:(start ^ " to " ^ target)
                ~printer:(fun d -> match d with None -> "none" | Some d -> string_of_int d)
                (Solver.distance custom_dict ~lock:p.lock start target)
                (Some p.optimal_steps))
        [
          ("cold", "warm", None);
          ("bond", "loud", Some 1);
          ("cold", "word", None);
          ("bond", "lord", Some 1);
        ] );
    ( "custom: every difficulty is reachable from the step count" >:: fun _ ->
      (* Asked of custom itself, over the chain, rather than of a copy of the
         rule written out here: a copy would agree with itself whatever
         difficulty_of_steps did. One end of the chain reaches the other in
         seven steps and nothing shorter, so walking the target back along it
         walks the step count down through all three bands. *)
      List.iter
        (fun (target, steps, expected) ->
          match
            Puzzle.custom chain_dict ~start:"felt" ~target ~lock_position:None
          with
          | Error e -> assert_failure (target ^ ": " ^ e)
          | Ok (p : Puzzle.t) ->
              assert_equal
                ~msg:(target ^ ": steps")
                ~printer:string_of_int steps p.optimal_steps;
              assert_equal
                ~msg:(target ^ ": difficulty")
                ~printer:name expected p.difficulty)
        [
          ("meat", 3, Puzzle.Easy);
          ("mean", 4, Puzzle.Easy);
          ("lean", 5, Puzzle.Medium);
          ("leak", 6, Puzzle.Medium);
          ("weak", 7, Puzzle.Hard);
        ] );
    ( "custom: a start that is not a word" >:: fun _ ->
      assert_custom_error custom_dict ~start:"wrom" ~target:"warm"
        ~lock_position:None {|"wrom" is not a word|} );
    ( "custom: a target that is not a word" >:: fun _ ->
      assert_custom_error custom_dict ~start:"cold" ~target:"wrom"
        ~lock_position:None {|"wrom" is not a word|} );
    ( "custom: words of different lengths" >:: fun _ ->
      (* The dictionary has to hold both words, or the membership check above
         this one fires first and we learn nothing about the length check. *)
      assert_custom_error
        (Dictionary.of_words [ "bad"; "cold" ])
        ~start:"bad" ~target:"cold" ~lock_position:None
        "words must be the same length";
      (* Both ways round, since the check is symmetric and a typo in it
         would not be. *)
      assert_custom_error
        (Dictionary.of_words [ "bad"; "cold" ])
        ~start:"cold" ~target:"bad" ~lock_position:None
        "words must be the same length" );
    ( "custom: a lock the two words do not share, numbered for the player"
    >:: fun _ ->
      (* Position 1 counting from 0 is letter 2 to the player: cold has o
         there and warm has a. *)
      assert_custom_error custom_dict ~start:"cold" ~target:"warm"
        ~lock_position:(Some 1)
        {|"cold" and "warm" don't share letter 2|} );
    ( "custom: words that cannot be connected at all" >:: fun _ ->
      (* hood is in the dictionary with no neighbor in it. *)
      assert_custom_error custom_dict ~start:"cold" ~target:"hood"
        ~lock_position:None {|"cold" and "hood" can't be connected|} );
    ( "custom: words the lock cannot connect, though a ladder exists" >:: fun _ ->
      (* The message has to be the lock's, not "can't be connected": these
         two do connect, in four steps, just not without changing the b. *)
      assert_bool "bad and beg are connected without the lock"
        (Solver.distance detour_dict ~lock:None "bad" "beg" = Some 4);
      assert_custom_error detour_dict ~start:"bad" ~target:"beg"
        ~lock_position:(Some 0)
        "no ladder connects these words without changing letter 1" );
    ( "custom: a lock position the words do not have" >:: fun _ ->
      (* Not a message from the design doc, which does not list this case;
         it beats indexing past the end of the word. *)
      assert_custom_error custom_dict ~start:"cold" ~target:"warm"
        ~lock_position:(Some 9) {|"cold" has no letter 10|} );
  ]

(* ------------------------------------------------------------------ *)
(* generate                                                           *)
(* ------------------------------------------------------------------ *)

(* The real lists, loaded once. `full` carries the frequencies, because the
   rating multiplies familiarity weights and without them every word would
   count as rare. *)
let lists =
  lazy
    ( Dictionary.load_frequencies
        (Dictionary.load "../data/words.txt")
        "../data/frequency.txt",
      Dictionary.load "../data/common.txt" )

let modes = [ Puzzle.Classic; Puzzle.Locked_letter ]

(* Five seeds for each difficulty and mode. Enough that a generator which
   only works by luck shows up, few enough that the suite stays quick. *)
let seeds = [ 1; 2; 3; 17; 99 ]

let each_puzzle f =
  let full, common = Lazy.force lists in
  List.iter
    (fun difficulty ->
      List.iter
        (fun mode ->
          List.iter
            (fun seed ->
              let rng = Random.State.make [| seed |] in
              let label =
                Printf.sprintf "%s %s seed %d" (name difficulty)
                  (mode_name mode) seed
              in
              match
                Puzzle.generate ~full ~common (rating difficulty) mode rng
              with
              | None -> assert_failure (label ^ ": no puzzle generated")
              | Some p -> f ~full ~common ~difficulty ~mode ~label p)
            seeds)
        modes)
    difficulties

let generate_tests =
  [
    ( "generate: a puzzle for every difficulty and mode" >:: fun _ ->
      (* The first thing to know, and not a given: Hard wants a five-letter
         pair six to nine steps apart, both words common, and in locked letter
         mode a lock that bites. *)
      each_puzzle (fun ~full:_ ~common:_ ~difficulty ~mode:_ ~label p ->
          assert_equal
            ~msg:(label ^ ": difficulty")
            ~printer:name difficulty p.difficulty) );
    ( "generate: both words come from the common list, at the right length"
    >:: fun _ ->
      each_puzzle (fun ~full:_ ~common ~difficulty ~mode:_ ~label p ->
          let length = Puzzle.word_length difficulty in
          List.iter
            (fun (which, word) ->
              assert_bool
                (Printf.sprintf "%s: %s %S is not in common" label which word)
                (Dictionary.mem common word);
              assert_equal
                ~msg:(Printf.sprintf "%s: length of %s %S" label which word)
                ~printer:string_of_int length (String.length word))
            [ ("start", p.start); ("target", p.target) ];
          assert_bool
            (label ^ ": start and target are the same word")
            (not (String.equal p.start p.target))) );
    ( "generate: optimal_steps is the real distance, and in range" >:: fun _ ->
      each_puzzle (fun ~full ~common:_ ~difficulty ~mode:_ ~label p ->
          let low, high = Puzzle.step_range difficulty in
          assert_bool
            (Printf.sprintf "%s: %d steps is outside %d-%d" label
               p.optimal_steps low high)
            (p.optimal_steps >= low && p.optimal_steps <= high);
          (* Searched over full, under the puzzle's own lock. *)
          assert_equal
            ~msg:(label ^ ": optimal_steps against a fresh search")
            ~printer:string_of_int p.optimal_steps
            (match Solver.distance full ~lock:p.lock p.start p.target with
            | Some d -> d
            | None -> assert_failure (label ^ ": no ladder at all"))) );
    ( "generate: the puzzle is actually solvable under its lock" >:: fun _ ->
      each_puzzle (fun ~full ~common:_ ~difficulty:_ ~mode:_ ~label p ->
          match Solver.best_ladder full ~lock:p.lock p.start p.target with
          | None -> assert_failure (label ^ ": no ladder")
          | Some ladder ->
              assert_bool
                (label ^ ": the ladder it would show is not valid")
                (Ladder.is_valid full ~lock:p.lock ladder);
              assert_equal
                ~msg:(label ^ ": the ladder's length against optimal_steps")
                ~printer:string_of_int p.optimal_steps
                (List.length ladder - 1)) );
    ( "generate: a lock in locked letter mode and none in classic" >:: fun _ ->
      each_puzzle (fun ~full:_ ~common:_ ~difficulty:_ ~mode ~label p ->
          match (mode, p.lock) with
          | Puzzle.Classic, None -> ()
          | Puzzle.Classic, Some _ ->
              assert_failure (label ^ ": a classic puzzle has a lock")
          | Puzzle.Locked_letter, None ->
              assert_failure (label ^ ": a locked letter puzzle has no lock")
          | Puzzle.Locked_letter, Some lock ->
              (* Both ends have to respect it, or the puzzle is unplayable
                 from its first move. *)
              assert_bool
                (label ^ ": the start breaks its own lock")
                (Ladder.respects_lock ~lock:(Some lock) p.start);
              assert_bool
                (label ^ ": the target breaks the lock")
                (Ladder.respects_lock ~lock:(Some lock) p.target);
              assert_bool
                (Printf.sprintf "%s: lock position %d is outside the word"
                   label lock.position)
                (lock.position >= 0
                && lock.position < String.length p.start)) );
    ( "generate: the lock costs the player something, when it can" >:: fun _ ->
      (* The point of the mode: a lock that changed nothing would make a
         classic puzzle with a box drawn on it. The interface says the
         generator *prefers* such a target rather than requiring one, and it
         has to -- a lock leaves a three-letter word only two positions to
         move in, so an Easy start sometimes reaches nothing at an allowed
         distance that the lock also bites on. So the property is exactly
         that: whenever a biting target was available from the start the
         generator chose, the target it picked is one of them. *)
      each_puzzle (fun ~full ~common ~difficulty ~mode ~label p ->
          match (mode, p.lock) with
          | Puzzle.Classic, _ | _, None -> ()
          | Puzzle.Locked_letter, Some _ ->
              let low, high = Puzzle.step_range difficulty in
              let unlocked =
                Solver.stats_from full ~lock:None p.start
              in
              (* The same question the generator asks of a candidate. *)
              let bites target (s : Solver.stats) =
                match List.assoc_opt target unlocked with
                | None -> false
                | Some (plain : Solver.stats) ->
                    s.distance > plain.distance || s.ladders < plain.ladders
              in
              let biting =
                Solver.stats_from full ~lock:p.lock p.start
                |> List.filter (fun (target, (s : Solver.stats)) ->
                       (not (String.equal target p.start))
                       && s.distance >= low && s.distance <= high
                       && Dictionary.mem common target
                       && bites target s)
                |> List.map fst
              in
              if biting <> [] then
                assert_bool
                  (Printf.sprintf
                     "%s: picked %S, which the lock leaves alone, when %d                       target(s) it bites on were available"
                     label p.target (List.length biting))
                  (List.mem p.target biting)) );
    ( "generate: the same seed gives the same puzzle" >:: fun _ ->
      (* Api takes the rng from its caller, so a seeded run has to be
         repeatable for a server test to be able to pin a response. *)
      let full, common = Lazy.force lists in
      List.iter
        (fun difficulty ->
          List.iter
            (fun mode ->
              let generate () =
                Puzzle.generate ~full ~common (rating difficulty) mode
                  (Random.State.make [| 7 |])
              in
              let shown = function
                | None -> "none"
                | Some p -> show_puzzle p
              in
              assert_equal
                ~msg:(name difficulty ^ " " ^ mode_name mode)
                ~printer:shown (generate ()) (generate ()))
            modes)
        difficulties );
    ( "generate: different seeds do not all give the same puzzle" >:: fun _ ->
      (* The other half: a generator that ignored its rng would pass every
         test above. *)
      let full, common = Lazy.force lists in
      let pairs =
        List.map
          (fun seed ->
            match
              Puzzle.generate ~full ~common 0.5 Puzzle.Classic
                (Random.State.make [| seed |])
            with
            | None -> assert_failure ("no puzzle for seed " ^ string_of_int seed)
            | Some p -> (p.start, p.target))
          [ 1; 2; 3; 4; 5; 6; 7; 8 ]
      in
      assert_bool "every seed gave the same pair"
        (List.length (List.sort_uniq compare pairs) > 1) );
    ( "generate: Easy locked letter, over enough seeds to catch a 5% failure"
    >:: fun _ ->
      (* The regression this guards: the lock preference was once a filter,
         and a locked three-letter graph is sparse enough that about one Easy
         start in twenty reached no biting target at an allowed distance and
         the generator gave up. Five seeds per mode missed it. This is the
         cheapest combination to generate, so it can afford the seeds that
         would have caught it. *)
      let full, common = Lazy.force lists in
      let failures =
        List.filter
          (fun seed ->
            Puzzle.generate ~full ~common 0. Puzzle.Locked_letter
              (Random.State.make [| seed |])
            = None)
          (List.init 60 (fun i -> i + 1))
      in
      assert_equal
        ~msg:
          ("seeds that generated nothing: "
          ^ String.concat " " (List.map string_of_int failures))
        ~printer:string_of_int 0 (List.length failures) );
    ( "generate: nothing to generate from gives None rather than looping"
    >:: fun _ ->
      let full, _ = Lazy.force lists in
      let empty = Dictionary.of_words [] in
      List.iter
        (fun difficulty ->
          List.iter
            (fun mode ->
              assert_equal
                ~msg:(name difficulty ^ " " ^ mode_name mode)
                ~printer:(function None -> "none" | Some p -> show_puzzle p)
                None
                (Puzzle.generate ~full ~common:empty (rating difficulty) mode
                   (Random.State.make [| 1 |])))
            modes)
        difficulties );
    ( "generate: a start with nothing to aim at gives None once the retries \
       run out"
    >:: fun _ ->
      (* The other two None cases above never pick a start at all: one list is
         empty and the other has no word of the right length. Here the start
         is found every time and it is the targets that run out, since the
         only three-letter word in the list is the start itself. So this is
         the case that spends the whole retry budget and then gives up, which
         is the branch that keeps a generator that can find nothing from
         searching forever. *)
      let full, _ = Lazy.force lists in
      List.iter
        (fun mode ->
          assert_equal
            ~msg:(mode_name mode)
            ~printer:(function None -> "none" | Some p -> show_puzzle p)
            None
            (Puzzle.generate ~full ~common:(Dictionary.of_words [ "cat" ])
               0. mode (Random.State.make [| 1 |])))
        modes );
    ( "generate: the ladder it offers is made of words the player knows"
    >:: fun _ ->
      (* What the familiarity passes are for. A hint and a given-up solution
         both come from `best_ladder`, so a puzzle whose best ladder runs
         through a word outside the common list shows the player that word and
         calls it the answer. The passes ask for an all-common ladder first
         and settle by degrees, so this is a promise about the usual case and
         not about every case: locked five-letter ladders are long enough that
         the common list cannot always cover one, which is why Hard locked is
         the combination left out here and written up in the Readme instead. *)
      let full, common = Lazy.force lists in
      List.iter
        (fun (difficulty, mode) ->
          let odd =
            List.filter
              (fun seed ->
                match
                  Puzzle.generate ~full ~common (rating difficulty) mode
                    (Random.State.make [| seed |])
                with
                | None -> false
                | Some (p : Puzzle.t) -> (
                    match
                      Solver.best_ladder full ~lock:p.lock p.start p.target
                    with
                    | None -> false
                    | Some ladder ->
                        not (List.for_all (Dictionary.mem common) ladder)))
              (List.init 12 (fun i -> i + 1))
          in
          assert_equal
            ~msg:
              (name difficulty ^ " " ^ mode_name mode
             ^ ": seeds whose best ladder left the common list: "
              ^ String.concat " " (List.map string_of_int odd))
            ~printer:string_of_int 0 (List.length odd))
        [
          (Puzzle.Easy, Puzzle.Classic);
          (Puzzle.Easy, Puzzle.Locked_letter);
          (Puzzle.Medium, Puzzle.Classic);
          (Puzzle.Medium, Puzzle.Locked_letter);
          (Puzzle.Hard, Puzzle.Classic);
        ] );
    ( "generate: Hard does not sit at the bottom of its band" >:: fun _ ->
      (* The generator spends its three forgiveness searches on candidates
         whose step count is near what the level aims at -- 9 for Hard -- with
         a step of slack so the level keeps some variety. What this guards is
         the old behaviour underneath it: the step count used to be whatever
         the filters left most of, which is the bottom of the band, because a
         short ladder is likelier to be made of common words than a long one.
         Over these twelve seeds Hard came out above 6 steps five times, and
         before the aim was taken into account it was three; the assertion is
         set at a third of the seeds, well under the five, since what would
         count as a regression is Hard collapsing onto its floor again.

         Easy and Medium need no such guard: their bands are 3-4 and 4-6, so
         they cannot drift far, and pinning them to one step count each is the
         failure to watch for there, which the slack is what prevents. *)
      let full, common = Lazy.force lists in
      let floor = fst (Puzzle.step_range Puzzle.Hard) in
      let steps =
        List.filter_map
          (fun seed ->
            Puzzle.generate ~full ~common 1. Puzzle.Classic
              (Random.State.make [| seed |])
            |> Option.map (fun (p : Puzzle.t) -> p.optimal_steps))
          (List.init 12 (fun i -> i + 1))
      in
      let above = List.filter (fun s -> s > floor) steps in
      assert_bool
        (Printf.sprintf "only %d of %d above %d steps: %s"
           (List.length above) (List.length steps) floor
           (String.concat " " (List.map string_of_int steps)))
        (List.length above * 3 >= List.length steps) );
    ( "generate: a setting between the old buttons" >:: fun _ ->
      (* 0.8 is in the Hard third, so five letters and Hard's steps. *)
      let full, common = Lazy.force lists in
      match
        Puzzle.generate ~full ~common 0.8 Puzzle.Classic
          (Random.State.make [| 1 |])
      with
      | None -> assert_failure "no puzzle generated"
      | Some p ->
          let low, high = Puzzle.step_range Puzzle.Hard in
          assert_equal ~printer:name Puzzle.Hard p.difficulty;
          assert_equal ~printer:string_of_int 5 (String.length p.start);
          assert_bool "steps in Hard's range"
            (low <= p.optimal_steps && p.optimal_steps <= high) );
    ( "generate: moving the slider within a level changes the puzzle"
    >:: fun _ ->
      (* 0.34 is the bottom of Medium and 0.66 the top, so the top should
         average more steps over the same seeds. *)
      let full, common = Lazy.force lists in
      let total r =
        List.fold_left
          (fun sum seed ->
            match
              Puzzle.generate ~full ~common r Puzzle.Classic
                (Random.State.make [| seed |])
            with
            | None -> assert_failure "no puzzle generated"
            | Some p -> sum + p.optimal_steps)
          0 seeds
      in
      let bottom = total 0.34 and top = total 0.66 in
      assert_bool
        (Printf.sprintf "bottom %d steps, top %d steps" bottom top)
        (bottom < top) );
    ( "generate: a setting outside [0, 1] is clamped" >:: fun _ ->
      let full, common = Lazy.force lists in
      let generate r =
        Puzzle.generate ~full ~common r Puzzle.Classic
          (Random.State.make [| 2 |])
      in
      let shown = function None -> "none" | Some p -> show_puzzle p in
      assert_equal ~printer:shown (generate 0.) (generate (-3.));
      assert_equal ~printer:shown (generate 1.) (generate 7.) );
    ( "generate: a common list with no word of the needed length gives None"
    >:: fun _ ->
      (* Easy wants three letters, so a list of four-letter words leaves it
         nothing to start from. *)
      let full, _ = Lazy.force lists in
      assert_equal ~printer:(function None -> "none" | Some p -> show_puzzle p)
        None
        (Puzzle.generate ~full
           ~common:(Dictionary.of_words [ "cold"; "warm" ])
           0. Puzzle.Classic
           (Random.State.make [| 1 |])) );
  ]

let suite =
  "Puzzle"
  >::: table_tests @ json_tests @ hardness_tests @ custom_tests
       @ generate_tests

let () = run_test_tt_main suite
