(** Tests for [Search.Bfs], the general breadth-first search library.

    The library knows nothing about words, so neither do most of these tests:
    the graphs are built by hand from edge lists, over strings or integers.
    The one word-shaped graph is the [cold]-to-[warm] fragment from section 3
    of the design doc, which is there because the doc works out its distances
    and path counts by hand, giving us expected values we did not get from the
    code itself. *)

open OUnit2

module Bfs_string = Search.Bfs.Make (struct
  type t = string

  let compare = String.compare
end)

module Bfs_int = Search.Bfs.Make (struct
  type t = int

  let compare = Int.compare
end)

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

(** [random_graph ~nodes ~edges ~seed] is an undirected graph on
    [0, nodes) built from a plain linear congruential generator, so it is the
    same graph on every run and on every machine. It gives the cross-check
    below more shapes to work on than the hand-built graphs do, without
    turning into a different test each time it runs. *)
let random_graph ~nodes ~edges ~seed =
  let state = ref seed in
  let next bound =
    state := ((!state * 1103515245) + 12345) land 0x3FFFFFFF;
    !state mod bound
  in
  let rec build n acc =
    if n = 0 then acc
    else
      let a = next nodes in
      let b = next nodes in
      build (n - 1) ((a, b) :: acc)
  in
  undirected (build edges [])

(* ------------------------------------------------------------------ *)
(* shortest_path                                                     *)
(* ------------------------------------------------------------------ *)

(** [assert_steps ~neighbors ~show path] fails unless each node of [path] is a
    neighbor of the one before it. Checking the path is walkable keeps the
    tests below honest: an expected path written out by hand could agree with
    a buggy search on a graph we also got wrong. *)
let assert_steps ~neighbors ~show path =
  let rec walk = function
    | [] | [ _ ] -> ()
    | a :: (b :: _ as rest) ->
        assert_bool
          (show a ^ " is not a neighbor of " ^ show b)
          (List.mem b (neighbors a));
        walk rest
  in
  walk path

(* Two components that share no edge. *)
let split_graph = undirected [ ("a", "b"); ("b", "c"); ("x", "y") ]

(* A diamond where the first neighbor in order starts the long way round, so a
   search that followed one branch to the end would return a four-step path
   instead of the two-step one. *)
let long_way_first =
  undirected [ (0, 1); (1, 2); (2, 3); (3, 4); (0, 5); (5, 4) ]

let shortest_path_tests =
  [
    ( "shortest_path: cold to warm in four steps" >:: fun _ ->
      let path = Bfs_string.shortest_path ~neighbors:cold_warm "cold" "warm" in
      (* Of the three shortest ladders, neighbors being in alphabetical order
         picks this one: `card` is reached before `word`. *)
      assert_equal ~printer:show_path
        (Some [ "cold"; "cord"; "card"; "ward"; "warm" ])
        path;
      match path with
      | None -> assert_failure "expected a path"
      | Some path ->
          assert_steps ~neighbors:cold_warm ~show:quote path;
          assert_equal ~msg:"four steps is five words" ~printer:string_of_int 5
            (List.length path) );
    ( "shortest_path: both ends are included" >:: fun _ ->
      match Bfs_string.shortest_path ~neighbors:cold_warm "cold" "word" with
      | Some ([ "cold"; _; "word" ] as path) ->
          assert_steps ~neighbors:cold_warm ~show:quote path
      | other ->
          assert_failure ("expected a two-step path, got " ^ show_path other) );
    ( "shortest_path: start equal to goal is a path of one node" >:: fun _ ->
      assert_equal ~printer:show_path (Some [ "cold" ])
        (Bfs_string.shortest_path ~neighbors:cold_warm "cold" "cold") );
    ( "shortest_path: start equal to goal needs no edges" >:: fun _ ->
      (* A node on its own, not even in the graph, is still reachable from
         itself. *)
      assert_equal ~printer:show_path (Some [ "zzz" ])
        (Bfs_string.shortest_path ~neighbors:cold_warm "zzz" "zzz") );
    ( "shortest_path: None when the goal is in another component" >:: fun _ ->
      assert_equal ~printer:show_path None
        (Bfs_string.shortest_path ~neighbors:split_graph "a" "y") );
    ( "shortest_path: None when the goal is not in the graph" >:: fun _ ->
      assert_equal ~printer:show_path None
        (Bfs_string.shortest_path ~neighbors:cold_warm "cold" "zzz") );
    ( "shortest_path: None from a node with no neighbors" >:: fun _ ->
      assert_equal ~printer:show_path None
        (Bfs_string.shortest_path ~neighbors:(fun _ -> []) "a" "b") );
    ( "shortest_path: breadth first, not depth first" >:: fun _ ->
      assert_equal
        ~printer:(show_list string_of_int)
        [ 0; 5; 4 ]
        (Option.get (Bfs_int.shortest_path ~neighbors:long_way_first 0 4)) );
    ( "shortest_path: edges are directed" >:: fun _ ->
      let one_way = adjacency [ ("a", "b"); ("b", "c") ] in
      assert_equal ~printer:show_path
        (Some [ "a"; "b"; "c" ])
        (Bfs_string.shortest_path ~neighbors:one_way "a" "c");
      assert_equal ~msg:"and not backwards" ~printer:show_path None
        (Bfs_string.shortest_path ~neighbors:one_way "c" "a") );
    ( "shortest_path: a cycle does not trap the search" >:: fun _ ->
      let ring = adjacency [ (0, 1); (1, 2); (2, 3); (3, 0) ] in
      assert_equal
        ~printer:(show_list string_of_int)
        [ 0; 1; 2 ]
        (Option.get (Bfs_int.shortest_path ~neighbors:ring 0 2)) );
  ]

(* ------------------------------------------------------------------ *)
(* distances                                                         *)
(* ------------------------------------------------------------------ *)

(** [assert_by_distance ds] fails unless [ds] is in non-decreasing order of
    distance, which is the order {!Search.Bfs.Make.distances} promises. *)
let assert_by_distance ds =
  ignore
    (List.fold_left
       (fun previous (_, d) ->
         assert_bool "distances are out of order" (previous <= d);
         d)
       0 ds)

let distances_tests =
  [
    ( "distances: every word of the cold to warm graph" >:: fun _ ->
      assert_equal ~printer:show_distances
        [
          ("cold", 0);
          ("cord", 1);
          ("wold", 1);
          ("card", 2);
          ("word", 2);
          ("ward", 3);
          ("warm", 4);
        ]
        (Bfs_string.distances ~neighbors:cold_warm "cold") );
    ( "distances: the start is included at distance 0" >:: fun _ ->
      match Bfs_string.distances ~neighbors:cold_warm "word" with
      | ("word", 0) :: _ -> ()
      | ds -> assert_failure ("expected word at 0, got " ^ show_distances ds) );
    ( "distances: in increasing order of distance" >:: fun _ ->
      assert_by_distance (Bfs_string.distances ~neighbors:cold_warm "cold");
      assert_by_distance
        (Bfs_int.distances ~neighbors:(random_graph ~nodes:60 ~edges:90 ~seed:7) 0)
    );
    ( "distances: unreachable nodes are left out" >:: fun _ ->
      assert_equal ~printer:show_distances
        [ ("a", 0); ("b", 1); ("c", 2) ]
        (Bfs_string.distances ~neighbors:split_graph "a") );
    ( "distances: a node with no neighbors is alone at 0" >:: fun _ ->
      assert_equal ~printer:show_distances
        [ ("a", 0) ]
        (Bfs_string.distances ~neighbors:(fun _ -> []) "a") );
    ( "distances: follows edges only forwards" >:: fun _ ->
      let one_way = adjacency [ ("a", "b"); ("b", "c") ] in
      assert_equal ~printer:show_distances
        [ ("a", 0); ("b", 1); ("c", 2) ]
        (Bfs_string.distances ~neighbors:one_way "a");
      assert_equal ~printer:show_distances
        [ ("c", 0) ]
        (Bfs_string.distances ~neighbors:one_way "c") );
    ( "distances: agree with the length of shortest_path" >:: fun _ ->
      (* The two searches are written separately, so checking them against
         each other catches a mistake in either one. *)
      let neighbors = random_graph ~nodes:60 ~edges:90 ~seed:11 in
      let reached = Bfs_int.distances ~neighbors 0 in
      List.iter
        (fun (node, d) ->
          match Bfs_int.shortest_path ~neighbors 0 node with
          | None ->
              assert_failure
                (string_of_int node ^ " has a distance but no path")
          | Some path ->
              assert_equal
                ~msg:("path length to " ^ string_of_int node)
                ~printer:string_of_int d
                (List.length path - 1))
        reached;
      (* And nothing outside that set has a path at all. *)
      let rec check node =
        if node < 60 then begin
          if not (List.mem_assoc node reached) then
            assert_equal
              ~msg:(string_of_int node ^ " is unreachable")
              ~printer:show_path None
              (Option.map (List.map string_of_int)
                 (Bfs_int.shortest_path ~neighbors 0 node));
          check (node + 1)
        end
      in
      check 0 );
  ]

let suite =
  "Search.Bfs" >::: semiring_tests @ shortest_path_tests @ distances_tests
let () = run_test_tt_main suite
