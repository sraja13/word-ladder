open OUnit2
open Word_ladder

(* Printers, so a failed comparison shows the words or the number it got. *)
let print_words = String.concat " "
let assert_words = assert_equal ~printer:print_words
let assert_float = assert_equal ~printer:string_of_float

let dict =
  Dictionary.of_words
    [ "cold"; "cord"; "card"; "ward"; "warm"; "word"; "wold"; "gold"
    ; "colds"; "cat" ]

(* Runs [f] on a temp file containing [text]. *)
let with_file ctxt text f =
  let path, channel = bracket_tmpfile ctxt in
  output_string channel text;
  close_out channel;
  f path

(* Fails unless [f ()] raises [Sys_error], which is what the loading
   functions promise on a file that cannot be read. *)
let assert_sys_error f =
  match f () with
  | _ -> assert_failure "expected Sys_error"
  | exception Sys_error _ -> ()

(* Cleans up the input words. *)
let test_of_words _ =
  let messy =
    Dictionary.of_words [ "Cold"; "COLD"; "cold"; "don't"; "a b"; "abc1"; "" ]
  in
  assert_equal ~printer:string_of_int 1 (Dictionary.size messy);
  assert_equal true (Dictionary.mem messy "cold");
  assert_equal false (Dictionary.mem messy "don't");
  assert_equal ~printer:string_of_int 0
    (Dictionary.size (Dictionary.of_words []))

(* Finds only real words. *)
let test_mem _ =
  assert_equal true (Dictionary.mem dict "cord");
  assert_equal false (Dictionary.mem dict "cald");
  assert_equal false (Dictionary.mem dict "col");
  assert_equal false (Dictionary.mem dict "")

(* Filters by length, sorted. *)
let test_words_of_length _ =
  assert_words
    [ "card"; "cold"; "cord"; "gold"; "ward"; "warm"; "wold"; "word" ]
    (Dictionary.words_of_length dict 4);
  assert_words [ "cat" ] (Dictionary.words_of_length dict 3);
  assert_words [] (Dictionary.words_of_length dict 7)

(* Finds words one letter away. *)
let test_neighbors _ =
  assert_words [ "cord"; "gold"; "wold" ] (Dictionary.neighbors dict "cold");
  assert_words [ "card"; "cold"; "word" ] (Dictionary.neighbors dict "cord");
  assert_words [] (Dictionary.neighbors dict "cat")

(* Works for non-words too. *)
let test_neighbors_of_unknown_word _ =
  assert_words [ "card"; "cold" ] (Dictionary.neighbors dict "cald")

(* Skips the bucket for one position, so that letter never changes. *)
let test_neighbors_except _ =
  (* cold's neighbors are cord, gold and wold. Position 0 drops gold and
     wold; position 2 drops cord. *)
  assert_words [ "cord" ] (Dictionary.neighbors_except dict ~position:0 "cold");
  assert_words [ "gold"; "wold" ]
    (Dictionary.neighbors_except dict ~position:2 "cold");
  (* A position past the end skips nothing. *)
  assert_words [ "cord"; "gold"; "wold" ]
    (Dictionary.neighbors_except dict ~position:9 "cold")

(* Reads a word file. *)
let test_load ctxt =
  with_file ctxt "cold\nCord\ndon't\n" (fun path ->
      let loaded = Dictionary.load path in
      assert_equal ~printer:string_of_int 2 (Dictionary.size loaded);
      assert_equal true (Dictionary.mem loaded "cord"));
  assert_sys_error (fun () -> Dictionary.load "no_such_file.txt")

(* Common words score higher. *)
let test_familiarity _ =
  assert_float 0.1 (Dictionary.familiarity dict "cold");
  let counted =
    Dictionary.with_frequencies dict
      [ ("cord", 50); ("cold", 900); ("wold", 1); ("zebra", 5000) ]
  in
  let familiarity = Dictionary.familiarity counted in
  assert_float 1.0 (familiarity "cold");
  assert_float 0.1 (familiarity "gold");
  assert_float 0.1 (familiarity "zebra");
  assert_bool "more used words are at least as familiar"
    (familiarity "cold" >= familiarity "cord"
    && familiarity "cord" >= familiarity "wold");
  assert_equal false (Dictionary.mem counted "zebra");
  assert_equal (Dictionary.size dict) (Dictionary.size counted)

(* Reads a count file. *)
let test_load_frequencies ctxt =
  with_file ctxt "cold\t900\ncord\t50\n" (fun path ->
      let counted = Dictionary.load_frequencies dict path in
      assert_float 1.0 (Dictionary.familiarity counted "cold");
      assert_float 0.1 (Dictionary.familiarity counted "gold"));
  assert_sys_error (fun () ->
      Dictionary.load_frequencies dict "no_such_file.txt")

(* Rejects bad lines. *)
let test_malformed_frequencies ctxt =
  List.iter
    (fun text ->
      with_file ctxt text (fun path ->
          match Dictionary.load_frequencies dict path with
          | _ -> assert_failure ("expected Failure on " ^ String.escaped text)
          | exception Failure _ -> ()))
    [ "cold\n"; "cold\tmany\n"; "cold\t9\t9\n" ]

(* Checks the real word lists. *)
let test_real_lists _ =
  let full = Dictionary.load "../data/words.txt" in
  let common = Dictionary.load "../data/common.txt" in
  assert_equal true (Dictionary.mem full "cold");
  assert_equal false (Dictionary.mem full "cald");
  List.iter
    (fun length ->
      let words = Dictionary.words_of_length common length in
      assert_bool "has common words" (words <> []);
      assert_bool "common words are in the full list"
        (List.for_all (Dictionary.mem full) words))
    [ 3; 4; 5 ]

let differ_by_one a b =
  String.length a = String.length b
  && List.length
       (List.filter Fun.id
          (List.init (String.length a) (fun i -> a.[i] <> b.[i])))
     = 1

(* INVARIANT: [neighbors] matches a full scan. *)
let test_neighbors_match_full_scan =
  let gen_word =
    QCheck2.Gen.(string_size ~gen:(char_range 'a' 'c') (int_range 1 4))
  in
  QCheck2.Test.make ~name:"neighbors match a full scan"
    ~print:QCheck2.Print.(pair string (list string))
    QCheck2.Gen.(pair gen_word (list_size (int_range 0 30) gen_word))
    (fun (word, words) ->
      Dictionary.neighbors (Dictionary.of_words words) word
      = List.filter (differ_by_one word) (List.sort_uniq String.compare words))

let series =
  "Dictionary tests"
  >::: [ "of_words" >:: test_of_words
       ; "mem" >:: test_mem
       ; "words_of_length" >:: test_words_of_length
       ; "neighbors" >:: test_neighbors
       ; "neighbors of unknown word" >:: test_neighbors_of_unknown_word
       ; "neighbors_except" >:: test_neighbors_except
       ; "load" >:: test_load
       ; "familiarity" >:: test_familiarity
       ; "load_frequencies" >:: test_load_frequencies
       ; "malformed frequencies" >:: test_malformed_frequencies
       ; "real word lists" >:: test_real_lists
       ; QCheck_ounit.to_ounit2_test test_neighbors_match_full_scan ]

let () = run_test_tt_main series
