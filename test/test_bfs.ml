(** Tests for [Search.Bfs], the general breadth-first search library.

    The library knows nothing about words, so neither do most of these tests:
    the graphs are built by hand from edge lists, over strings or integers.
    The one word-shaped graph is the [cold]-to-[warm] fragment from section 3
    of the design doc, which is there because the doc works out its distances
    and path counts by hand, giving us expected values we did not get from the
    code itself. *)

open OUnit2

(* ------------------------------------------------------------------ *)
(* Building graphs                                                    *)
(* ------------------------------------------------------------------ *)

(** [adjacency edges] is a neighbor function for the directed graph with
    exactly [edges]. Neighbor lists come back sorted, so a search over them is
    deterministic and the tests can name the path they expect. *)
let adjacency edges node =
  List.filter_map (fun (a, b) -> if a = node then Some b else None) edges
  |> List.sort_uniq compare

(** [undirected edges] is a neighbor function for the graph with an edge in
    both directions for every pair in [edges]. *)
let undirected edges =
  adjacency (edges @ List.map (fun (a, b) -> (b, a)) edges)

(** The fragment of the word graph drawn in section 3 of the design doc:

    {v
            cord ── card
           /    \       \
       cold      \       ward ── warm
           \      \     /
            wold ── word
    v} *)
let cold_warm =
  undirected
    [
      ("cold", "cord");
      ("cold", "wold");
      ("cord", "card");
      ("cord", "word");
      ("wold", "word");
      ("card", "ward");
      ("word", "ward");
      ("ward", "warm");
    ]

(* ------------------------------------------------------------------ *)
(* Printers                                                          *)
(* ------------------------------------------------------------------ *)

let quote s = "\"" ^ s ^ "\""
let show_list show xs = "[" ^ String.concat "; " (List.map show xs) ^ "]"
let show_path = function None -> "None" | Some p -> show_list quote p

let show_pairs show_key show_value =
  show_list (fun (k, v) -> show_key k ^ " -> " ^ show_value v)

let show_distances = show_pairs quote string_of_int

(* ------------------------------------------------------------------ *)
(* Suite                                                             *)
(* ------------------------------------------------------------------ *)

let suite = "Search.Bfs" >::: []
let () = run_test_tt_main suite
