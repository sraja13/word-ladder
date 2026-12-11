(* The interface in bfs.mli says what each of these is for; the comments here
   say how it works. Both module types are repeated from the interface because
   a module type has to be defined in the implementation as well. *)

module type NODE = sig
  type t

  val compare : t -> t -> int
end

module type SEMIRING = sig
  type t

  val zero : t
  val one : t
  val plus : t -> t -> t
  val times : t -> t -> t
end

(* Counting shortest paths: with every node weight [one = 1], extending a path
   leaves its value alone and merging two sets of paths adds their sizes, so a
   node's value ends up being how many shortest paths reach it. *)
module Count = struct
  type t = int

  let zero = 0
  let one = 1
  let plus = ( + )
  let times = ( * )
end

(* Adding up weighted paths: [times] multiplies a path's node weights together
   and [plus] totals the products, so a node's value is the summed weight of
   all its shortest paths. Used to ask how much good-word choice a puzzle
   offers in total. *)
module Sum_product = struct
  type t = float

  let zero = 0.
  let one = 1.
  let plus = ( +. )
  let times = ( *. )
end

(* Keeping only the best weighted path: same [times] as above, but [plus]
   takes the larger of two path weights instead of totalling them, so a node's
   value is the weight of its single best shortest path. [Float.max] is the
   [plus] here, and [0.] its identity on the non-negative weights we use, so
   the semiring laws still hold. Used to pick the ladder to show a player. *)
module Max_product = struct
  type t = float

  let zero = 0.
  let one = 1.
  let plus = Float.max
  let times = ( *. )
end

(* Two semirings run side by side: each operation works on the left component
   with [A] and the right with [B], and neither side can see the other. Since
   the laws hold componentwise, the pair is a semiring whenever both halves
   are, which lets one search compute two summaries for the price of one. *)
module Product (A : SEMIRING) (B : SEMIRING) = struct
  type t = A.t * B.t

  let zero = (A.zero, B.zero)
  let one = (A.one, B.one)
  let plus (a, b) (a', b') = (A.plus a a', B.plus b b')
  let times (a, b) (a', b') = (A.times a a', B.times b b')
end

(* A queue as a pair of lists: [front] is popped from, [back] is pushed onto
   in reverse and flipped when [front] runs out. Each element is moved once,
   so pushing and popping are O(1) amortized and the queue stays immutable. *)
module Fifo = struct
  type 'a t = { front : 'a list; back : 'a list }

  let empty = { front = []; back = [] }

  (* Newest element goes on the front of [back], so [back] is in reverse
     arrival order and reversing it restores the queue order. *)
  let push x q = { q with back = x :: q.back }
  let singleton x = push x empty

  (* Takes the oldest element off [front]. When [front] is empty, flips
     [back] into place and retries; the recursion goes around at most once,
     because after the flip [front] holds everything [back] did. *)
  let rec pop q =
    match q.front with
    | x :: front -> Some (x, { q with front })
    | [] -> (
        match q.back with
        | [] -> None
        | back -> pop { front = List.rev back; back = [] })
end

module Make (Node : NODE) = struct
  (* Node-keyed maps are how every search below remembers what it has seen.
     [Node.compare] is the only thing the library knows about a node, which is
     why a map and not a hash table. *)
  module Map = Map.Make (Node)

  type neighbors = Node.t -> Node.t list

  let shortest_path ~neighbors start goal =
    (* [parents] doubles as the visited set: a node is in it once discovered,
       mapped to the node it was discovered from ([None] for [start]). A node
       is recorded the moment it is enqueued, which is what makes the first
       path found to [goal] a shortest one. *)

    (* Walks the parent links from [node] back to [start], building the path
       forwards in [acc] as it goes, so the result reads start to goal. *)
    let rec rebuild parents node acc =
      match Map.find node parents with
      | None -> node :: acc
      | Some parent -> rebuild parents parent (node :: acc)
    in
    (* Looks at the neighbors [vs] of the node [u] just popped, one at a time.
       An already-discovered neighbor is skipped; a new one is recorded with
       [u] as its parent and enqueued for its own turn. The goal is checked
       here, at discovery, rather than when it is popped, so the search stops
       as soon as the goal is seen instead of first expanding everything else
       at the same distance. *)
    let rec scan u vs queue parents =
      match vs with
      | [] -> advance queue parents
      | v :: vs ->
          if Map.mem v parents then scan u vs queue parents
          else
            let parents = Map.add v (Some u) parents in
            if Node.compare v goal = 0 then Some (rebuild parents v [])
            else scan u vs (Fifo.push v queue) parents
    (* Takes the next node off the queue and scans it. An empty queue means
       everything reachable has been visited without finding the goal. *)
    and advance queue parents =
      match Fifo.pop queue with
      | None -> None
      | Some (u, queue) -> scan u (neighbors u) queue parents
    in
    (* [scan] only ever tests newly discovered nodes against the goal, and
       [start] is never discovered, so the equal case is settled up front. *)
    if Node.compare start goal = 0 then Some [ start ]
    else advance (Fifo.singleton start) (Map.singleton start None)

  let distances ~neighbors start =
    (* [dist] is both the visited set and the answer being built: a node is
       added with its distance when it is enqueued, and never revisited, so
       the distance first recorded is the shortest one. [acc] collects nodes
       as they are popped, newest first, and is reversed at the end; since the
       queue hands nodes back in non-decreasing distance, that puts the result
       in increasing order of distance. *)
    let rec advance queue dist acc =
      match Fifo.pop queue with
      | None -> List.rev acc
      | Some (u, queue) ->
          let d = Map.find u dist in
          (* Every neighbor not yet seen sits one step further out than [u]. *)
          let queue, dist =
            List.fold_left
              (fun (queue, dist) v ->
                if Map.mem v dist then (queue, dist)
                else (Fifo.push v queue, Map.add v (d + 1) dist))
              (queue, dist) (neighbors u)
          in
          advance queue dist ((u, d) :: acc)
    in
    advance (Fifo.singleton start) (Map.singleton start 0) []

  module Paths (S : SEMIRING) = struct
    type summary = { distance : int; value : S.t }

    let summarize ~neighbors ~weight start =
      (* Nodes come off the queue in non-decreasing distance, so every node at
         distance [d] is processed before any node at distance [d + 1] is
         popped. A node's value is therefore complete when it is popped: all
         of its predecessors on shortest paths have already contributed. That
         is also why [weight] is called at most once per node, and why [acc]
         reversed at the end is in increasing order of distance. *)
      let rec advance queue state acc =
        match Fifo.pop queue with
        | None -> List.rev acc
        | Some (u, queue) ->
            let ({ distance = d; value } as summary) = Map.find u state in
            (* What [u] passes on: its own value extended by its weight. The
               start node contributes [S.one] unweighted, so that a node's
               value multiplies the weights of a path's interior nodes only. *)
            let extended =
              if Node.compare u start = 0 then value
              else S.times value (weight u)
            in
            (* Each neighbor falls into one of three cases, told apart by the
               distance already recorded for it. *)
            let queue, state =
              List.fold_left
                (fun (queue, state) v ->
                  match Map.find_opt v state with
                  (* First time [v] is seen: [u] gives it both its distance
                     and its starting value, and it joins the queue. *)
                  | None ->
                      ( Fifo.push v queue,
                        Map.add v { distance = d + 1; value = extended } state
                      )
                  | Some v_summary when v_summary.distance = d + 1 ->
                      (* Another shortest path to a node already discovered at
                         this distance. *)
                      let value = S.plus v_summary.value extended in
                      (queue, Map.add v { v_summary with value } state)
                  (* [v] is at distance [d] or less, so no shortest path to it
                     runs through [u]. *)
                  | Some _ -> (queue, state))
                (queue, state) (neighbors u)
            in
            advance queue state ((u, summary) :: acc)
      in
      (* The start is at distance 0 and its value is [S.one], the value of a
         path with no interior nodes. *)
      advance (Fifo.singleton start)
        (Map.singleton start { distance = 0; value = S.one })
        []
  end
end
