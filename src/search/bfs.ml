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

module Count = struct
  type t = int

  let zero = 0
  let one = 1
  let plus = ( + )
  let times = ( * )
end

module Sum_product = struct
  type t = float

  let zero = 0.
  let one = 1.
  let plus = ( +. )
  let times = ( *. )
end

module Max_product = struct
  type t = float

  let zero = 0.
  let one = 1.
  let plus = Float.max
  let times = ( *. )
end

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
  let push x q = { q with back = x :: q.back }
  let singleton x = push x empty

  let rec pop q =
    match q.front with
    | x :: front -> Some (x, { q with front })
    | [] -> (
        match q.back with
        | [] -> None
        | back -> pop { front = List.rev back; back = [] })
end

module Make (Node : NODE) = struct
  module Map = Map.Make (Node)

  type neighbors = Node.t -> Node.t list

  let shortest_path ~neighbors start goal =
    (* [parents] doubles as the visited set: a node is in it once discovered,
       mapped to the node it was discovered from ([None] for [start]). A node
       is recorded the moment it is enqueued, which is what makes the first
       path found to [goal] a shortest one. *)
    let rec rebuild parents node acc =
      match Map.find node parents with
      | None -> node :: acc
      | Some parent -> rebuild parents parent (node :: acc)
    in
    let rec scan u vs queue parents =
      match vs with
      | [] -> advance queue parents
      | v :: vs ->
          if Map.mem v parents then scan u vs queue parents
          else
            let parents = Map.add v (Some u) parents in
            if Node.compare v goal = 0 then Some (rebuild parents v [])
            else scan u vs (Fifo.push v queue) parents
    and advance queue parents =
      match Fifo.pop queue with
      | None -> None
      | Some (u, queue) -> scan u (neighbors u) queue parents
    in
    if Node.compare start goal = 0 then Some [ start ]
    else advance (Fifo.singleton start) (Map.singleton start None)

  let distances ~neighbors start =
    let rec advance queue dist acc =
      match Fifo.pop queue with
      | None -> List.rev acc
      | Some (u, queue) ->
          let d = Map.find u dist in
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
         of its predecessors on shortest paths have already contributed. *)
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
            let queue, state =
              List.fold_left
                (fun (queue, state) v ->
                  match Map.find_opt v state with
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
      advance (Fifo.singleton start)
        (Map.singleton start { distance = 0; value = S.one })
        []
  end
end
