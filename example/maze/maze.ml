(* The search library on a graph that has nothing to do with words: a 4x4
   grid maze with three walls. Nodes are (row, column) pairs. *)

module Maze = Search.Bfs.Make (struct
  type t = int * int

  let compare = compare
end)

let size = 4
let walls = [ (1, 1); (1, 2); (2, 1) ]

(* The graph is this function. Nothing else describes the maze. *)
let neighbors (row, col) =
  [ (row - 1, col); (row + 1, col); (row, col - 1); (row, col + 1) ]
  |> List.filter (fun (r, c) ->
         r >= 0 && r < size && c >= 0 && c < size
         && not (List.mem (r, c) walls))

let () =
  match Maze.shortest_path ~neighbors (0, 0) (3, 3) with
  | None -> print_endline "no route"
  | Some path ->
      path
      |> List.map (fun (r, c) -> Printf.sprintf "(%d,%d)" r c)
      |> String.concat " -> " |> print_endline
