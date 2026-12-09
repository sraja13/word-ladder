(* Stubs so Game can build. Sahana is writing the real versions. *)

let neighbors _ ~lock:_ _ = failwith "Solver.neighbors: not implemented"

let shortest_ladder _ ~lock:_ _ _ =
  failwith "Solver.shortest_ladder: not implemented"

let best_ladder _ ~lock:_ _ _ = failwith "Solver.best_ladder: not implemented"
let distance _ ~lock:_ _ _ = failwith "Solver.distance: not implemented"

let distances_from _ ~lock:_ _ =
  failwith "Solver.distances_from: not implemented"

type stats = {
  distance : int;
  ladders : int;
  weighted_ladders : float;
  easiest_weight : float;
}
[@@deriving yojson]

let stats_from _ ~lock:_ _ = failwith "Solver.stats_from: not implemented"

let forgiveness _ ~lock:_ _ _ =
  failwith "Solver.forgiveness: not implemented"
