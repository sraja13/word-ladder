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

(* ------------------------------------------------------------------ *)
(* Semirings                                                         *)
(* ------------------------------------------------------------------ *)

(** The laws {!Search.Bfs.SEMIRING} asks for, checked on sample values. They
    are what makes a summary independent of the order in which the search
    happens to find paths, so a semiring that breaks one would give answers
    that depend on neighbor ordering. *)
module Semiring_laws (S : Search.Bfs.SEMIRING) = struct
  let tests ~name ~equal ~show samples =
    let eq what a b = assert_equal ~msg:what ~cmp:equal ~printer:show a b in
    let each f = List.iter f samples in
    let pairs f = each (fun a -> each (fun b -> f a b)) in
    let triples f = each (fun a -> pairs (fun b c -> f a b c)) in
    let test what f = name ^ ": " ^ what >:: fun _ -> f () in
    [
      test "plus is associative" (fun () ->
          triples (fun a b c ->
              eq "plus assoc" (S.plus (S.plus a b) c) (S.plus a (S.plus b c))));
      test "plus is commutative" (fun () ->
          pairs (fun a b -> eq "plus comm" (S.plus a b) (S.plus b a)));
      test "zero is the identity for plus" (fun () ->
          each (fun a -> eq "plus zero" a (S.plus a S.zero)));
      test "times is associative" (fun () ->
          triples (fun a b c ->
              eq "times assoc" (S.times (S.times a b) c)
                (S.times a (S.times b c))));
      test "one is the identity for times" (fun () ->
          each (fun a -> eq "times one" a (S.times a S.one)));
      test "times distributes over plus" (fun () ->
          triples (fun a b c ->
              eq "distributivity"
                (S.times (S.plus a b) c)
                (S.plus (S.times a c) (S.times b c))));
    ]
end

let int_equal = Int.equal

(* Semiring values are built up by repeated multiplication, so exact float
   equality is too strict to compare them by. *)
let float_equal a b = Float.abs (a -. b) <= 1e-12

module Count_laws = Semiring_laws (Search.Bfs.Count)
module Sum_product_laws = Semiring_laws (Search.Bfs.Sum_product)

let semiring_tests =
  Count_laws.tests ~name:"Count" ~equal:int_equal ~show:string_of_int
    [ 0; 1; 2; 3; 7 ]
  @ Sum_product_laws.tests ~name:"Sum_product" ~equal:float_equal
      ~show:string_of_float [ 0.; 1.; 0.1; 0.4; 2.5 ]
  @ [
      ("Count: counts with + and *" >:: fun _ ->
         assert_equal ~printer:string_of_int 0 Search.Bfs.Count.zero;
         assert_equal ~printer:string_of_int 1 Search.Bfs.Count.one;
         assert_equal ~printer:string_of_int 5 (Search.Bfs.Count.plus 2 3);
         assert_equal ~printer:string_of_int 6 (Search.Bfs.Count.times 2 3));
      ( "Sum_product: adds and multiplies weights" >:: fun _ ->
        let open Search.Bfs.Sum_product in
        assert_equal ~printer:string_of_float 0. zero;
        assert_equal ~printer:string_of_float 1. one;
        assert_equal ~cmp:float_equal ~printer:string_of_float 0.5
          (plus 0.1 0.4);
        assert_equal ~cmp:float_equal ~printer:string_of_float 0.04
          (times 0.1 0.4) );
    ]

let suite = "Search.Bfs" >::: semiring_tests
let () = run_test_tt_main suite
