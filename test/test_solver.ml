(** Tests for word ladders as a graph problem.

    The dictionary is the fragment of the word graph drawn in section 3 of the
    design doc, built with [Dictionary.of_words] so these tests need no data
    files and the graph stays small enough to work out by hand. Two words are
    left out of the frequency counts, which makes them the only rare ones:
    [Dictionary.familiarity] gives every ranked word in a list this short
    [1.0], and an unranked word [0.1]. Two weights are all it takes to tell
    the measures apart, so the middle tier is left to the dictionary's own
    tests.

    The distances, ladder counts and weights expected below are worked out in
    the comments next to them, from the graph rather than by running the code
    they check. *)

open OUnit2
open Word_ladder

(** {v
            cord ── card
           /    \       \
       cold      \       ward ── warm
           \      \     /
            wold ── word
    v}

    [pond] is in the dictionary too, with no neighbor in it, so there is a
    four-letter word that no ladder from [cold] can reach. *)
let words =
  [ "cold"; "cord"; "wold"; "card"; "word"; "ward"; "warm"; "pond" ]

(* wold and card are the words left unranked, so they are the rare ones. That
   makes `cold cord word ward warm` the one good ladder from cold to warm: its
   interior words are worth 1.0 * 1.0 * 1.0, against 0.1 for each of the other
   two, so best_ladder has to disagree with a merely shortest one. *)
let dict =
  Dictionary.with_frequencies
    (Dictionary.of_words words)
    [
      ("cold", 100);
      ("cord", 90);
      ("word", 80);
      ("ward", 70);
      ("warm", 60);
      ("pond", 50);
    ]

(* The lock used throughout: a w in position 0 leaves the chain
   wold - word - ward - warm, and shuts out cold, cord and card. *)
let w_lock = Some { Ladder.position = 0; letter = 'w' }

(* ------------------------------------------------------------------ *)
(* Printers                                                           *)
(* ------------------------------------------------------------------ *)

let quote s = "\"" ^ s ^ "\""
let show_words ws = "[" ^ String.concat "; " (List.map quote ws) ^ "]"
let show_ladder = function None -> "None" | Some l -> show_words l
let show_int_opt = function None -> "None" | Some d -> string_of_int d

let show_float_opt = function
  | None -> "None"
  | Some f -> Printf.sprintf "%.6f" f

let show_distances ds =
  "["
  ^ String.concat "; " (List.map (fun (w, d) -> Printf.sprintf "%s=%d" w d) ds)
  ^ "]"

let show_stats_list ss =
  "["
  ^ String.concat "; "
      (List.map
         (fun (w, (s : Solver.stats)) ->
           Printf.sprintf "%s=(%d, %d, %.4f, %.4f)" w s.distance s.ladders
             s.weighted_ladders s.easiest_weight)
         ss)
  ^ "]"

let float_equal a b = Float.abs (a -. b) <= 1e-12

let stats_equal (w, (a : Solver.stats)) (w', (b : Solver.stats)) =
  String.equal w w' && Int.equal a.distance b.distance
  && Int.equal a.ladders b.ladders
  && float_equal a.weighted_ladders b.weighted_ladders
  && float_equal a.easiest_weight b.easiest_weight

let stats_lists_equal a b =
  List.length a = List.length b && List.for_all2 stats_equal a b

(* ------------------------------------------------------------------ *)
(* Helpers                                                            *)
(* ------------------------------------------------------------------ *)

(* A ladder's interior words: both ends are given rather than chosen, so they
   are the words whose familiarity the measures multiply. *)
let interior = function
  | [] | [ _ ] -> []
  | _ :: rest -> (
      match List.rev rest with [] -> [] | _ :: before -> List.rev before)

(* The product the Max_product and Sum_product measures are built out of. *)
let interior_weight ladder =
  List.fold_left
    (fun product word -> product *. Dictionary.familiarity dict word)
    1.0 (interior ladder)

let sorted_by_word pairs =
  List.sort (fun (a, _) (b, _) -> String.compare a b) pairs

let reachable_from start =
  List.map fst (Solver.distances_from dict ~lock:None start)

(* ------------------------------------------------------------------ *)
(* familiarity, so the weights below are on the record                *)
(* ------------------------------------------------------------------ *)

let fixture_tests =
  [
    ( "the fixture's weights are the two the tests assume" >:: fun _ ->
      List.iter
        (fun (word, expected) ->
          assert_equal
            ~msg:("familiarity " ^ quote word)
            ~cmp:float_equal ~printer:string_of_float expected
            (Dictionary.familiarity dict word))
        [
          ("cold", 1.0);
          ("cord", 1.0);
          ("word", 1.0);
          ("ward", 1.0);
          ("warm", 1.0);
          ("wold", 0.1);
          ("card", 0.1);
        ] );
  ]

(* ------------------------------------------------------------------ *)
(* neighbors                                                          *)
(* ------------------------------------------------------------------ *)

let neighbors_tests =
  [
    ( "neighbors: every word one letter away, alphabetically" >:: fun _ ->
      assert_equal ~printer:show_words
        [ "card"; "cold"; "word" ]
        (Solver.neighbors dict ~lock:None "cord") );
    ( "neighbors: none for a word with no neighbor in the dictionary"
    >:: fun _ ->
      assert_equal ~printer:show_words [] (Solver.neighbors dict ~lock:None "pond")
    );
    ( "neighbors: the word itself need not be in the dictionary" >:: fun _ ->
      (* corn is not in the word list, but cord is one letter away. *)
      assert_equal ~printer:show_words [ "cord" ]
        (Solver.neighbors dict ~lock:None "corn") );
    ( "neighbors: a lock drops the words that break it" >:: fun _ ->
      (* word's neighbors are cord, ward and wold; cord loses the lock. *)
      assert_equal ~printer:show_words [ "ward"; "wold" ]
        (Solver.neighbors dict ~lock:w_lock "word") );
    ( "neighbors: the lock is applied to the neighbors, not to the word"
    >:: fun _ ->
      (* cold breaks the lock itself and still has the neighbor wold, which
         does not: the interface promises every word one letter away that
         respects the lock, and says nothing about the word handed in. What
         keeps a locked-out word out of a ladder is that it appears in no
         neighbor list, so no search reaches it, and that the functions below
         rule out a locked-out start themselves. *)
      assert_equal ~printer:show_words [ "wold" ]
        (Solver.neighbors dict ~lock:w_lock "cold") );
  ]

(* ------------------------------------------------------------------ *)
(* shortest_ladder and distance                                       *)
(* ------------------------------------------------------------------ *)

let shortest_ladder_tests =
  [
    ( "shortest_ladder: a valid ladder of the shortest length" >:: fun _ ->
      (* Four steps from cold to warm, by the distances in the design doc. *)
      match Solver.shortest_ladder dict ~lock:None "cold" "warm" with
      | None -> assert_failure "no ladder from cold to warm"
      | Some ladder ->
          assert_equal ~msg:"five words, so four steps" ~printer:string_of_int 5
            (List.length ladder);
          assert_equal ~msg:"starts at cold" ~printer:quote "cold"
            (List.hd ladder);
          assert_equal ~msg:"ends at warm" ~printer:quote "warm"
            (List.nth ladder 4);
          assert_bool ("not a valid ladder: " ^ show_words ladder)
            (Ladder.is_valid dict ~lock:None ladder) );
    ( "shortest_ladder: the start alone when it is the target" >:: fun _ ->
      assert_equal ~printer:show_ladder (Some [ "cold" ])
        (Solver.shortest_ladder dict ~lock:None "cold" "cold") );
    ( "shortest_ladder: the two words of a one-step ladder" >:: fun _ ->
      assert_equal ~printer:show_ladder
        (Some [ "cold"; "cord" ])
        (Solver.shortest_ladder dict ~lock:None "cold" "cord") );
    ( "shortest_ladder: none to an unreachable word of the same length"
    >:: fun _ ->
      assert_equal ~printer:show_ladder None
        (Solver.shortest_ladder dict ~lock:None "cold" "pond") );
    ( "shortest_ladder: none between words of different lengths" >:: fun _ ->
      assert_equal ~printer:show_ladder None
        (Solver.shortest_ladder dict ~lock:None "cold" "cat") );
    ( "shortest_ladder: under a lock, only words that respect it" >:: fun _ ->
      match Solver.shortest_ladder dict ~lock:w_lock "wold" "warm" with
      | None -> assert_failure "no locked ladder from wold to warm"
      | Some ladder ->
          assert_equal ~printer:show_words
            [ "wold"; "word"; "ward"; "warm" ]
            ladder;
          assert_bool "not valid under the lock"
            (Ladder.is_valid dict ~lock:w_lock ladder) );
    ( "shortest_ladder: none when the start breaks the lock" >:: fun _ ->
      (* cold has no w, so no ladder from it respects the lock, however well
         connected the rest of the graph is. *)
      assert_equal ~printer:show_ladder None
        (Solver.shortest_ladder dict ~lock:w_lock "cold" "warm") );
    ( "shortest_ladder: none when the start breaks the lock and is the target"
    >:: fun _ ->
      (* The one-word ladder [cold] is not valid under this lock either. *)
      assert_equal ~printer:show_ladder None
        (Solver.shortest_ladder dict ~lock:w_lock "cold" "cold") );
    ( "shortest_ladder: none when the target breaks the lock" >:: fun _ ->
      assert_equal ~printer:show_ladder None
        (Solver.shortest_ladder dict ~lock:w_lock "warm" "cold") );
  ]

let distance_tests =
  [
    ( "distance: steps, not words" >:: fun _ ->
      assert_equal ~msg:"cold to warm" ~printer:show_int_opt (Some 4)
        (Solver.distance dict ~lock:None "cold" "warm");
      assert_equal ~msg:"cold to cord" ~printer:show_int_opt (Some 1)
        (Solver.distance dict ~lock:None "cold" "cord") );
    ( "distance: no steps to the start itself" >:: fun _ ->
      assert_equal ~printer:show_int_opt (Some 0)
        (Solver.distance dict ~lock:None "cold" "cold") );
    ( "distance: none without a ladder" >:: fun _ ->
      assert_equal ~msg:"unreachable" ~printer:show_int_opt None
        (Solver.distance dict ~lock:None "cold" "pond");
      assert_equal ~msg:"different lengths" ~printer:show_int_opt None
        (Solver.distance dict ~lock:None "cold" "cat");
      assert_equal ~msg:"start breaks the lock" ~printer:show_int_opt None
        (Solver.distance dict ~lock:w_lock "cold" "warm") );
    ( "distance: agrees with the length of shortest_ladder" >:: fun _ ->
      List.iter
        (fun target ->
          let steps = Solver.distance dict ~lock:None "cold" target in
          let ladder = Solver.shortest_ladder dict ~lock:None "cold" target in
          assert_equal
            ~msg:("cold to " ^ quote target)
            ~printer:show_int_opt steps
            (Option.map (fun l -> List.length l - 1) ladder))
        words );
  ]

(* ------------------------------------------------------------------ *)
(* distances_from                                                     *)
(* ------------------------------------------------------------------ *)

let distances_from_tests =
  [
    ( "distances_from: every reachable word with its distance" >:: fun _ ->
      (* Straight off the graph: two words one step out, two at two steps,
         then ward and warm. pond is unreachable, so it is absent. *)
      assert_equal ~printer:show_distances
        [
          ("card", 2);
          ("cold", 0);
          ("cord", 1);
          ("ward", 3);
          ("warm", 4);
          ("wold", 1);
          ("word", 2);
        ]
        (sorted_by_word (Solver.distances_from dict ~lock:None "cold")) );
    ( "distances_from: nearest first" >:: fun _ ->
      let ds = List.map snd (Solver.distances_from dict ~lock:None "cold") in
      let rec non_decreasing = function
        | [] | [ _ ] -> true
        | a :: (b :: _ as rest) -> a <= b && non_decreasing rest
      in
      assert_bool
        ("not in increasing order of distance: "
        ^ String.concat " " (List.map string_of_int ds))
        (non_decreasing ds) );
    ( "distances_from: a lock cuts the graph down to the chain" >:: fun _ ->
      assert_equal ~printer:show_distances
        [ ("ward", 2); ("warm", 3); ("wold", 0); ("word", 1) ]
        (sorted_by_word (Solver.distances_from dict ~lock:w_lock "wold")) );
  ]

(* ------------------------------------------------------------------ *)
(* stats_from                                                         *)
(* ------------------------------------------------------------------ *)

(* Worked out from the graph, with cord, word, ward and warm worth 1.0 and
   wold and card worth 0.1. The ladder counts are the ones section 3 of the
   design doc works out by hand: word is reached from both cord and wold so it
   has 2, ward adds card's 1 to word's 2, and warm inherits 3.

   The three ladders from cold to warm and their interior products:

     cold cord card ward warm   1.0 * 0.1 * 1.0 = 0.1
     cold cord word ward warm   1.0 * 1.0 * 1.0 = 1.0
     cold wold word ward warm   0.1 * 1.0 * 1.0 = 0.1

   so warm's weighted_ladders is 0.1 + 1.0 + 0.1 and its easiest_weight is the
   best of the three. A word one step out has no interior word at all, which
   leaves an empty product of 1.0. *)
let expected_stats =
  [
    ("card", { Solver.distance = 2; ladders = 1; weighted_ladders = 1.0; easiest_weight = 1.0 });
    ("cold", { Solver.distance = 0; ladders = 1; weighted_ladders = 1.0; easiest_weight = 1.0 });
    ("cord", { Solver.distance = 1; ladders = 1; weighted_ladders = 1.0; easiest_weight = 1.0 });
    ("ward", { Solver.distance = 3; ladders = 3; weighted_ladders = 1.2; easiest_weight = 1.0 });
    ("warm", { Solver.distance = 4; ladders = 3; weighted_ladders = 1.2; easiest_weight = 1.0 });
    ("wold", { Solver.distance = 1; ladders = 1; weighted_ladders = 1.0; easiest_weight = 1.0 });
    ("word", { Solver.distance = 2; ladders = 2; weighted_ladders = 1.1; easiest_weight = 1.0 });
  ]

let stats_from_tests =
  [
    ( "stats_from: the counts and weights worked out from the graph"
    >:: fun _ ->
      assert_equal ~cmp:stats_lists_equal ~printer:show_stats_list
        expected_stats
        (sorted_by_word (Solver.stats_from dict ~lock:None "cold")) );
    ( "stats_from: nearest first, and only reachable words" >:: fun _ ->
      let ss = Solver.stats_from dict ~lock:None "cold" in
      let rec non_decreasing = function
        | [] | [ _ ] -> true
        | (a : Solver.stats) :: (b :: _ as rest) ->
            a.distance <= b.distance && non_decreasing rest
      in
      assert_bool "not in increasing order of distance"
        (non_decreasing (List.map snd ss));
      assert_bool "pond is unreachable and should be absent"
        (not (List.mem_assoc "pond" ss)) );
    ( "stats_from: the same words and distances as distances_from" >:: fun _ ->
      assert_equal ~printer:show_distances
        (sorted_by_word (Solver.distances_from dict ~lock:None "cold"))
        (sorted_by_word
           (List.map
              (fun (w, (s : Solver.stats)) -> (w, s.distance))
              (Solver.stats_from dict ~lock:None "cold"))) );
    ( "stats_from: a lock is respected" >:: fun _ ->
      let ss = Solver.stats_from dict ~lock:w_lock "wold" in
      assert_equal ~msg:"only the chain is reachable" ~printer:show_words
        [ "ward"; "warm"; "wold"; "word" ]
        (List.sort String.compare (List.map fst ss));
      (* A chain offers one ladder to each of its words. *)
      List.iter
        (fun (word, (s : Solver.stats)) ->
          assert_equal
            ~msg:("ladders to " ^ quote word)
            ~printer:string_of_int 1 s.ladders)
        ss );
  ]

(* ------------------------------------------------------------------ *)
(* best_ladder                                                        *)
(* ------------------------------------------------------------------ *)

let best_ladder_tests =
  [
    ( "best_ladder: the shortest ladder of the most familiar words"
    >:: fun _ ->
      (* The only one of the three worth 1.0; the other two go through a rare
         word. A merely shortest ladder is free to pick either of those. *)
      assert_equal ~printer:show_ladder
        (Some [ "cold"; "cord"; "word"; "ward"; "warm" ])
        (Solver.best_ladder dict ~lock:None "cold" "warm") );
    ( "best_ladder: no longer than a shortest ladder" >:: fun _ ->
      List.iter
        (fun target ->
          match
            ( Solver.best_ladder dict ~lock:None "cold" target,
              Solver.distance dict ~lock:None "cold" target )
          with
          | Some ladder, Some steps ->
              assert_equal
                ~msg:("steps to " ^ quote target)
                ~printer:string_of_int steps
                (List.length ladder - 1)
          | None, None -> ()
          | best, steps ->
              assert_failure
                (quote target ^ ": " ^ show_ladder best ^ " against "
               ^ show_int_opt steps))
        words );
    ( "best_ladder: always a valid ladder" >:: fun _ ->
      List.iter
        (fun target ->
          match Solver.best_ladder dict ~lock:None "cold" target with
          | None -> ()
          | Some ladder ->
              assert_bool
                (quote target ^ ": " ^ show_words ladder ^ " is not valid")
                (Ladder.is_valid dict ~lock:None ladder))
        words );
    ( "best_ladder: its interior weight is the easiest_weight of stats_from"
    >:: fun _ ->
      (* Two different searches, one from the start and one from the target,
         have to agree about the best ladder's weight. *)
      List.iter
        (fun (target, (s : Solver.stats)) ->
          match Solver.best_ladder dict ~lock:None "cold" target with
          | None -> assert_failure (quote target ^ " is rated but has no ladder")
          | Some ladder ->
              assert_equal
                ~msg:("weight of the best ladder to " ^ quote target)
                ~cmp:float_equal ~printer:string_of_float s.easiest_weight
                (interior_weight ladder))
        (Solver.stats_from dict ~lock:None "cold") );
    ( "best_ladder: the start alone when it is the target" >:: fun _ ->
      assert_equal ~printer:show_ladder (Some [ "cold" ])
        (Solver.best_ladder dict ~lock:None "cold" "cold") );
    ( "best_ladder: the mirror of the ladder the other way round" >:: fun _ ->
      assert_equal ~printer:show_ladder
        (Some [ "warm"; "ward"; "word"; "cord"; "cold" ])
        (Solver.best_ladder dict ~lock:None "warm" "cold") );
    ( "best_ladder: the same ladder every time" >:: fun _ ->
      assert_equal ~printer:show_ladder
        (Solver.best_ladder dict ~lock:None "cold" "warm")
        (Solver.best_ladder dict ~lock:None "cold" "warm") );
    ( "best_ladder: none without a ladder" >:: fun _ ->
      assert_equal ~msg:"unreachable" ~printer:show_ladder None
        (Solver.best_ladder dict ~lock:None "cold" "pond");
      assert_equal ~msg:"different lengths" ~printer:show_ladder None
        (Solver.best_ladder dict ~lock:None "cold" "cat");
      assert_equal ~msg:"start breaks the lock" ~printer:show_ladder None
        (Solver.best_ladder dict ~lock:w_lock "cold" "warm") );
    ( "best_ladder: under a lock, the chain is the only choice" >:: fun _ ->
      assert_equal ~printer:show_ladder
        (Some [ "wold"; "word"; "ward"; "warm" ])
        (Solver.best_ladder dict ~lock:w_lock "wold" "warm") );
  ]

(* ------------------------------------------------------------------ *)
(* forgiveness                                                        *)
(* ------------------------------------------------------------------ *)

let forgiveness_tests =
  [
    ( "forgiveness: the average share of moves that get closer" >:: fun _ ->
      (* Along cold cord word ward warm, with distances to warm of 4, 3, 2 and
         1, counting the moves open at each word and the ones that get closer:

           cold  moves cord wold        both closer         2/2
           cord  moves card cold word   card and word       2/3
           word  moves cord ward wold   ward only           1/3
           ward  moves card warm word   warm only           1/3

         warm itself is left out: the player never moves on from the target. *)
      let expected = (1.0 +. (2. /. 3.) +. (1. /. 3.) +. (1. /. 3.)) /. 4. in
      assert_equal ~cmp:(Option.equal float_equal) ~printer:show_float_opt
        (Some expected)
        (Solver.forgiveness dict ~lock:None "cold" "warm") );
    ( "forgiveness: one word's share, when the ladder is one step" >:: fun _ ->
      (* ward's three moves are card, warm and word, and only warm is closer. *)
      assert_equal ~cmp:(Option.equal float_equal) ~printer:show_float_opt
        (Some (1. /. 3.))
        (Solver.forgiveness dict ~lock:None "ward" "warm") );
    ( "forgiveness: a locked chain" >:: fun _ ->
      (* wold has its one move, word and ward have two each, and in every case
         exactly one of them gets closer: (1 + 1/2 + 1/2) / 3. *)
      assert_equal ~cmp:(Option.equal float_equal) ~printer:show_float_opt
        (Some (2. /. 3.))
        (Solver.forgiveness dict ~lock:w_lock "wold" "warm") );
    ( "forgiveness: in (0, 1] wherever there is a ladder" >:: fun _ ->
      List.iter
        (fun target ->
          match Solver.forgiveness dict ~lock:None "cold" target with
          | None -> ()
          | Some f ->
              assert_bool
                (quote target ^ ": " ^ string_of_float f ^ " is not in (0, 1]")
                (f > 0. && f <= 1.))
        (reachable_from "cold") );
    ( "forgiveness: none without a ladder" >:: fun _ ->
      assert_equal ~msg:"unreachable" ~printer:show_float_opt None
        (Solver.forgiveness dict ~lock:None "cold" "pond");
      assert_equal ~msg:"different lengths" ~printer:show_float_opt None
        (Solver.forgiveness dict ~lock:None "cold" "cat");
      assert_equal ~msg:"start breaks the lock" ~printer:show_float_opt None
        (Solver.forgiveness dict ~lock:w_lock "cold" "warm") );
    ( "forgiveness: none when the start is the target already" >:: fun _ ->
      (* Dropping the target leaves no word to average over. *)
      assert_equal ~printer:show_float_opt None
        (Solver.forgiveness dict ~lock:None "cold" "cold") );
  ]

(* ------------------------------------------------------------------ *)
(* JSON                                                               *)
(* ------------------------------------------------------------------ *)

(* stats is public in the interface and carries the measures Api sends to the
   solver page, so its derived conversion is part of what the module promises
   and is tested like the rest of it. Two of the four fields are floats, which
   is the half of a round trip worth doubting. *)
let show_stats s = Yojson.Safe.to_string (Solver.stats_to_yojson s)

let json_tests =
  [
    ( "JSON: stats survive a round trip" >:: fun _ ->
      List.iter
        (fun (s : Solver.stats) ->
          match Solver.stats_of_yojson (Solver.stats_to_yojson s) with
          | Error e -> assert_failure (show_stats s ^ ": " ^ e)
          | Ok back ->
              assert_bool
                (show_stats s ^ " came back as " ^ show_stats back)
                (stats_equal ("w", s) ("w", back)))
        [
          (* The real stats of cold-to-warm, and the degenerate ones of a
             target reached from itself. *)
          {
            Solver.distance = 4;
            ladders = 3;
            weighted_ladders = 1.02;
            easiest_weight = 1.0;
          };
          {
            Solver.distance = 0;
            ladders = 1;
            weighted_ladders = 1.0;
            easiest_weight = 1.0;
          };
        ] );
    ( "JSON: nonsense is rejected rather than accepted" >:: fun _ ->
      (* A reader that accepted this would hand Puzzle.hardness a stats block
         made of defaults. *)
      match Solver.stats_of_yojson (`String "cold") with
      | Error _ -> ()
      | Ok s -> assert_failure ("read stats out of a string: " ^ show_stats s)
    );
  ]

(* ------------------------------------------------------------------ *)
(* Properties                                                         *)
(* ------------------------------------------------------------------ *)

(* The fixture above is one graph, worked out by hand, which is what makes its
   expected answers checkable by eye. These say what should hold of every
   graph, on dictionaries small enough that ladders between the words actually
   exist: three letters to choose from and words of two to four letters, so
   the graph is dense and most pairs are connected.

   The property the design doc asks for is the first one. A ladder is an
   unprotected [string list] -- nothing in the type stops ["cold"; "zebra"]
   being passed around -- and this is what stands in for the type that would
   have ruled it out: whatever the solver returns, `Ladder.is_valid` accepts. *)

let gen_dictionary =
  let open QCheck2.Gen in
  (* One length per case: words of different lengths are never neighbors, so
     mixing them would only pad the dictionary with unreachable words. *)
  let* length = int_range 2 4 in
  let word = string_size ~gen:(char_range 'a' 'c') (pure length) in
  (* Enough words that a ladder usually exists, few enough to stay quick. *)
  let+ words = list_size (int_range 2 25) word in
  List.sort_uniq String.compare words

(* A dictionary, two of its own words, and a lock that half the cases use. The
   words come from the list so they are in the dictionary: the solver can
   search from a word that is not, but `Ladder.is_valid` would then reject the
   start, and the property would be failing for a reason it is not about. *)
let gen_case =
  let open QCheck2.Gen in
  let* words = gen_dictionary in
  let any = oneof_list words in
  let* start = any and* target = any in
  let length = String.length start in
  let* locked = bool in
  let+ position = int_range 0 (length - 1) in
  let lock =
    if locked then Some { Ladder.position; letter = start.[position] } else None
  in
  (words, start, target, lock)

let print_case (words, start, target, lock) =
  Printf.sprintf "dict=%s start=%s target=%s lock=%s" (show_words words)
    (quote start) (quote target)
    (match lock with
    | None -> "none"
    | Some { Ladder.position; letter } ->
        Printf.sprintf "%d=%c" position letter)

let for_each_case name property =
  QCheck_ounit.to_ounit2_test
    (QCheck2.Test.make ~name ~print:print_case ~count:300 gen_case property)

(* [start] is in the dictionary by construction, so the one way a returned
   ladder can fail is the solver's own doing. *)
let property_tests =
  [
    for_each_case "every ladder shortest_ladder returns is a valid ladder"
      (fun (words, start, target, lock) ->
        let dict = Dictionary.of_words words in
        match Solver.shortest_ladder dict ~lock start target with
        | None -> true
        | Some ladder ->
            Ladder.is_valid dict ~lock ladder
            && List.hd ladder = start
            && List.nth ladder (List.length ladder - 1) = target);
    for_each_case "every ladder best_ladder returns is a valid ladder"
      (fun (words, start, target, lock) ->
        let dict = Dictionary.of_words words in
        match Solver.best_ladder dict ~lock start target with
        | None -> true
        | Some ladder ->
            Ladder.is_valid dict ~lock ladder
            && List.hd ladder = start
            && List.nth ladder (List.length ladder - 1) = target);
    for_each_case "a ladder has one more word than the distance in steps"
      (fun (words, start, target, lock) ->
        let dict = Dictionary.of_words words in
        match
          ( Solver.shortest_ladder dict ~lock start target,
            Solver.distance dict ~lock start target )
        with
        | None, None -> true
        | Some ladder, Some distance -> List.length ladder = distance + 1
        (* One saying there is a ladder and the other that there is none would
           be the two searches disagreeing with each other. *)
        | _ -> false);
    for_each_case "best_ladder is no longer than a shortest one"
      (fun (words, start, target, lock) ->
        let dict = Dictionary.of_words words in
        match
          ( Solver.best_ladder dict ~lock start target,
            Solver.shortest_ladder dict ~lock start target )
        with
        (* Best means the most familiar words among the shortest ladders, so
           it is shortest too, and the two agree on whether one exists. *)
        | Some best, Some shortest -> List.length best = List.length shortest
        | None, None -> true
        | _ -> false);
    for_each_case "distances_from agrees with distance, word by word"
      (fun (words, start, _, lock) ->
        let dict = Dictionary.of_words words in
        Solver.distances_from dict ~lock start
        |> List.for_all (fun (word, distance) ->
               Solver.distance dict ~lock start word = Some distance));
    for_each_case "distances_from lists the reachable words, nearest first"
      (fun (words, start, _, lock) ->
        let dict = Dictionary.of_words words in
        let distances = List.map snd (Solver.distances_from dict ~lock start) in
        List.sort compare distances = distances);
    for_each_case "a locked ladder never moves the locked letter"
      (fun (words, start, target, lock) ->
        let dict = Dictionary.of_words words in
        match (lock, Solver.best_ladder dict ~lock start target) with
        | Some { Ladder.position; letter }, Some ladder ->
            List.for_all (fun word -> word.[position] = letter) ladder
        | _ -> true);
  ]

let suite =
  "Solver"
  >::: fixture_tests @ neighbors_tests @ shortest_ladder_tests @ distance_tests
       @ distances_from_tests @ stats_from_tests @ best_ladder_tests
       @ forgiveness_tests @ json_tests @ property_tests

let () = run_test_tt_main suite
