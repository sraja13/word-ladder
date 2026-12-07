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
  type neighbors = Node.t -> Node.t list

  let shortest_path ~neighbors:_ _start _goal =
    failwith "Bfs.shortest_path: not implemented"

  let distances ~neighbors:_ _start = failwith "Bfs.distances: not implemented"

  module Paths (S : SEMIRING) = struct
    type summary = { distance : int; value : S.t }

    let summarize ~neighbors:_ ~weight:_ _start =
      failwith "Bfs.Paths.summarize: not implemented"
  end
end
