(* Word ladders as a graph problem. Every function here is one or two searches
   from `Search.Bfs` over the graph whose nodes are words and whose edges are
   `neighbors` below; nothing in this module knows how the search works. *)

module Words = Search.Bfs.Make (struct
  type t = string

  let compare = String.compare
end)

(* The one edge function every search below uses. The lock is applied here,
   once, rather than at each call site: a word that breaks the lock is in no
   neighbor list, so no search reaches it, and a search under a lock explores
   only the sub-graph of words that respect it. Note the direction. The check
   is on the words handed back, not on [word] itself, which may well break the
   lock and still have neighbors that do not; `ends_respect_lock` is what
   settles the one word a neighbor list can never vouch for. *)
let neighbors dict ~lock word =
  match lock with
  | None -> Dictionary.neighbors dict word
  (* [word] has the locked letter, so only changing that position can break
     the lock: skip that bucket instead of filtering. *)
  | Some { Ladder.position; _ } when Ladder.respects_lock ~lock word ->
      Dictionary.neighbors_except dict ~position word
  (* [word] breaks the lock itself. No search hands one in, but the
     interface allows it, so filter the neighbors instead. *)
  | Some _ ->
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

module Best = Words.Paths (Search.Bfs.Max_product)
module Lookup = Map.Make (String)

(* One `Paths (Max_product)` search from [target], as a lookup. Searching from
   the target rather than the start is what makes the walk below possible: a
   word's value is then the weight of the best ladder from that word onwards,
   which is exactly what a walk heading towards the target has to compare.
   `best_ladder` and `forgiveness` each need one of these and no more, so the
   two share it. *)
let summaries_from dict ~lock target =
  Best.summarize ~neighbors:(neighbors dict ~lock)
    ~weight:(Dictionary.familiarity dict)
    target
  |> List.to_seq |> Lookup.of_seq

(* Walks from [start] down to the target of the search that produced
   [summaries], taking at each word the neighbor one step closer whose ladder
   onwards is the best. Greedy is right here, not merely good enough: the
   value the search left on a word already accounts for everything past it, so
   the best choice at each word cannot be improved on later. *)
let ladder_from ~dict ~lock ~summaries start =
  let score word (summary : Best.summary) =
    (* The weight of the best ladder from [word] onwards, [word] included. The
       target is the one word whose own weight should not count, being an end
       rather than an interior word, but it is also the only word at distance
       0 and so the only candidate whenever it is in the running, which leaves
       the choice below unaffected. *)
    Search.Bfs.Max_product.times summary.value (Dictionary.familiarity dict word)
  in
  let rec walk word (summary : Best.summary) acc =
    if summary.distance = 0 then Some (List.rev (word :: acc))
    else
      (* Every neighbor one step closer to the target; there is at least one,
         since the word is at a positive distance from a target it reaches. *)
      let closer =
        List.filter_map
          (fun next ->
            match Lookup.find_opt next summaries with
            | Some (next_summary : Best.summary)
              when next_summary.distance = summary.distance - 1 ->
                Some (next, next_summary)
            | _ -> None)
          (neighbors dict ~lock word)
      in
      (* Ties go to the first, and `Dictionary.neighbors` is alphabetical, so
         the ladder for a given start and target is always the same one. *)
      let best =
        List.fold_left
          (fun best (next, next_summary) ->
            match best with
            | Some (chosen, chosen_summary)
              when score chosen chosen_summary >= score next next_summary ->
                best
            | _ -> Some (next, next_summary))
          None closer
      in
      match best with
      | None -> None
      | Some (next, next_summary) -> walk next next_summary (word :: acc)
  in
  match Lookup.find_opt start summaries with
  | None -> None
  | Some summary -> walk start summary []

let best_ladder dict ~lock start target =
  if not (ends_respect_lock ~lock start target) then None
  else
    let summaries = summaries_from dict ~lock target in
    ladder_from ~dict ~lock ~summaries start

type stats = {
  distance : int;
  ladders : int;
  weighted_ladders : float; (* sum of ladder weights: cold->warm 3.9 *)
  easiest_weight : float; (* best ladder weight: cold->warm 1.0 *)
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

let forgiveness dict ~lock start target =
  if not (ends_respect_lock ~lock start target) then None
  else
    let summaries = summaries_from dict ~lock target in
    let distance_to_target word =
      Option.map
        (fun (summary : Best.summary) -> summary.distance)
        (Lookup.find_opt word summaries)
    in
    (* How forgiving one word is: the share of the moves open to the player
       there that are not a step backwards or sideways. Every word of a ladder
       has at least one legal move, the next word along, so there is always
       something to take the share of, and at least one of those moves gets
       closer, which is why the result is never 0. *)
    (* cold->warm: cold 2/15, cord 3/14, card 1/21, ward 1/19, avg ~ 0.11 *)
    let share word =
      let legal = neighbors dict ~lock word in
      let one_closer = Option.map pred (distance_to_target word) in
      let closer =
        List.filter (fun next -> distance_to_target next = one_closer) legal
      in
      float_of_int (List.length closer) /. float_of_int (List.length legal)
    in
    match ladder_from ~dict ~lock ~summaries start with
    | None -> None
    | Some ladder -> (
        (* The target is dropped: the player never moves on from it. That
           leaves nothing to average when the start is the target already. *)
        match List.filter (fun word -> not (String.equal word target)) ladder with
        | [] -> None
        | words ->
            let total = List.fold_left (fun acc word -> acc +. share word) 0. words in
            Some (total /. float_of_int (List.length words)))
