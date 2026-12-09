(* Word ladders as a graph problem. Every function here is one or two searches
   from `Search.Bfs` over the graph whose nodes are words and whose edges are
   `neighbors` below; nothing in this module knows how the search works. *)

module Words = Search.Bfs.Make (struct
  type t = string

  let compare = String.compare
end)

(* The one edge function every search below uses. The lock is applied here,
   once, rather than at each call site: a locked word is simply not adjacent
   to anything, so a search under a lock explores only the sub-graph of words
   that respect it. *)
let neighbors dict ~lock word =
  List.filter (Ladder.respects_lock ~lock) (Dictionary.neighbors dict word)

(* A ladder's words must all respect the lock, and `neighbors` guarantees that
   for every word it hands back, which leaves only the two ends to check. The
   target is already covered, since a locked-out target is in no neighbor list
   and so is unreachable, but `start` is never anybody's neighbor: without
   this, a search from a locked-out start would return a ladder that breaks
   the lock at its first word. *)
let ends_respect_lock ~lock start target =
  Ladder.respects_lock ~lock start && Ladder.respects_lock ~lock target

let shortest_ladder dict ~lock start target =
  if not (ends_respect_lock ~lock start target) then None
  else Words.shortest_path ~neighbors:(neighbors dict ~lock) start target

let distance dict ~lock start target =
  (* The ladder's length, not its step count: `shortest_path` includes both
     ends, so a one-step ladder is two words. *)
  Option.map (fun ladder -> List.length ladder - 1)
    (shortest_ladder dict ~lock start target)

let distances_from dict ~lock start =
  Words.distances ~neighbors:(neighbors dict ~lock) start

(* Still stubs. The interface says what each one will do; they fail rather
   than return a wrong answer. *)
let best_ladder _ ~lock:_ _ _ = failwith "Solver.best_ladder: not implemented"

type stats = {
  distance : int;
  ladders : int;
  weighted_ladders : float;
  easiest_weight : float;
}
[@@deriving yojson]

(* The three measures as one semiring, so the three numbers come out of a
   single search instead of three. Nothing is shared between the components:
   `Product` applies every operation to each side, which is exactly what makes
   the triple a semiring too, and the search cannot tell it is carrying three
   values rather than one. *)
module Measures =
  Search.Bfs.Product
    (Search.Bfs.Count)
    (Search.Bfs.Product (Search.Bfs.Sum_product) (Search.Bfs.Max_product))

module Rated = Words.Paths (Measures)

let stats_from dict ~lock start =
  (* Each component gets the weight its measure calls for: `Count` counts
     ladders, so every word weighs `one` and multiplying along a path changes
     nothing; the other two multiply familiarity, one totalling the products
     over all shortest ladders and the other keeping the largest. *)
  let weight word =
    let familiarity = Dictionary.familiarity dict word in
    (Search.Bfs.Count.one, (familiarity, familiarity))
  in
  Rated.summarize ~neighbors:(neighbors dict ~lock) ~weight start
  |> List.map (fun (word, (summary : Rated.summary)) ->
         let ladders, (weighted_ladders, easiest_weight) = summary.value in
         ( word,
           { distance = summary.distance; ladders; weighted_ladders;
             easiest_weight } ))

let forgiveness _ ~lock:_ _ _ =
  failwith "Solver.forgiveness: not implemented"
