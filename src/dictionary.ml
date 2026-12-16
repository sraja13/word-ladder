module String_map = Map.Make (String)
module String_set = Set.Make (String)

(* A word with one letter missing: "cold" without its "l" is
   [{ before = "co"; after = "d" }]. Words sharing a pattern are one letter
   apart. *)
module Pattern = struct
  type t = { before : string; after : string }

  let compare (a : t) (b : t) : int =
    match String.compare a.before b.before with
    | 0 -> String.compare a.after b.after
    | order -> order
end

module Pattern_map = Map.Make (Pattern)

(* The words, their graph, and how common each is. *)
type t = {
  words : String_set.t; (* Every valid word. *)
  buckets : string list Pattern_map.t; (* co, d -> ["cord"; "cold"] *)
  ranks : int String_map.t; (* 0 is the most used word. *)
}

(* Nonempty and only letters a to z. *)
let is_word (s : string) : bool =
  s <> "" && String.for_all (fun c -> 'a' <= c && c <= 'z') s

(* [patterns "cold"] is ("", "old"), ("c", "ld"), ("co", "d"), ("col", ""). *)
let patterns (word : string) : Pattern.t list =
  let length = String.length word in
  List.init length (fun i ->
      {
        Pattern.before = String.sub word 0 i;
        after = String.sub word (i + 1) (length - i - 1);
      })

(* Adds [word] to each of its patterns' buckets. *)
let add_to_buckets (word : string) (buckets : string list Pattern_map.t) :
    string list Pattern_map.t =
  List.fold_left
    (fun buckets pattern -> Pattern_map.add_to_list pattern word buckets)
    buckets (patterns word)

(* Cleans the words into a set, then fills the buckets. *)
let of_words (words : string list) : t =
  let words =
    words
    |> List.map String.lowercase_ascii
    |> List.filter is_word
    |> String_set.of_list (* Removes duplicates. *)
  in
  let buckets = String_set.fold add_to_buckets words Pattern_map.empty in
  { words; buckets; ranks = String_map.empty }

(* A file's trimmed, nonblank lines. *)
let read_lines (path : string) : string list =
  In_channel.with_open_text path In_channel.input_all
  |> String.split_on_char '\n'
  |> List.map String.trim
  |> List.filter (fun line -> line <> "")

(* A dictionary from a file of one word per line. *)
let load (path : string) : t = of_words (read_lines path)

(* Is [word] in the dictionary? *)
let mem (dict : t) (word : string) : bool = String_set.mem word dict.words

(* Number of words. *)
let size (dict : t) : int = String_set.cardinal dict.words

(* All words with [n] letters, in order. *)
let words_of_length (dict : t) (n : int) : string list =
  String_set.elements dict.words
  |> List.filter (fun word -> String.length word = n)

(* Every word in the buckets of [patterns], except [word] itself. *)
let words_sharing (dict : t) (word : string) (patterns : Pattern.t list) :
    string list =
  patterns
  |> List.concat_map (fun pattern ->
         Pattern_map.find_opt pattern dict.buckets
         |> Option.value ~default:[])
  (* A word is in its own buckets, so remove it. *)
  |> List.filter (fun neighbor -> neighbor <> word)
  |> List.sort String.compare

(* Words one letter away: everything sharing a pattern with [word]. *)
let neighbors (dict : t) (word : string) : string list =
  words_sharing dict word (patterns word)

(* The same, but skipping the bucket for [position], so [word]'s letter there
   never changes. Pattern i is the one missing letter i. *)
let neighbors_except (dict : t) ~(position : int) (word : string) :
    string list =
  patterns word
  |> List.filteri (fun i _ -> i <> position)
  |> words_sharing dict word

(* Ranks words by count, 0 being the most used. *)
let with_frequencies (dict : t) (counts : (string * int) list) : t =
  let ranks =
    counts
    (* Skip words we don't have. *)
    |> List.filter (fun (word, _) -> mem dict word)
    (* Highest count first. *)
    |> List.sort (fun (_, a) (_, b) -> Int.compare b a)
    (* Position in the list is the rank. *)
    |> List.mapi (fun rank (word, _) -> (word, rank))
    |> String_map.of_list
  in
  { dict with ranks }

(* "cold<TAB>52" becomes ("cold", 52). *)
let parse_count (line : string) : string * int =
  match String.split_on_char '\t' line with
  | [ word; count ] -> (word, int_of_string count)
  | _ -> failwith ("expected word<TAB>count: " ^ line)

(* [with_frequencies] from a file of word<TAB>count lines. *)
let load_frequencies (dict : t) (path : string) : t =
  read_lines path |> List.map parse_count |> with_frequencies dict

(* The top 5,000 words are common and the next 2,000 are uncommon. *)
let common_cutoff = 5000
let uncommon_cutoff = 7000

(* 1.0 common, 0.4 uncommon, 0.1 rare. Weights ladders.
   e.g. cord -> 1.0, wold -> 0.4. A ladder's weight is the product over its
   middle words: cold cord card ward warm = 1.0 * 1.0 * 1.0 = 1.0. *)
let familiarity (dict : t) (word : string) : float =
  match String_map.find_opt word dict.ranks with
  | Some rank when rank < common_cutoff -> 1.0
  | Some rank when rank < uncommon_cutoff -> 0.4
  | _ -> 0.1 (* Rare or unranked. *)
