type status = In_progress | Won | Gave_up of string list [@@deriving yojson]

type t = {
  puzzle : Puzzle.t;
  ladder : string list; (* Oldest first, so it starts with the start word. *)
  hints_used : int;
  status : status;
}
[@@deriving yojson]

let start (puzzle : Puzzle.t) : t =
  { puzzle; ladder = [ puzzle.start ]; hints_used = 0; status = In_progress }

let puzzle (game : t) : Puzzle.t = game.puzzle
let ladder (game : t) : string list = game.ladder
let status (game : t) : status = game.status
let hints_used (game : t) : int = game.hints_used

(* Adds [word] to the end, and wins if it is the target. *)
let add_word (game : t) (word : string) : t =
  let status = if word = game.puzzle.target then Won else In_progress in
  { game with ladder = game.ladder @ [ word ]; status }

let guess (dict : Dictionary.t) (game : t) (word : string) :
    (t, Ladder.step_error) result =
  match game.status with
  | Won | Gave_up _ -> Ok game
  | In_progress ->
      Ladder.check_step dict ~lock:game.puzzle.lock ~ladder:game.ladder word
      |> Result.map (fun () -> add_word game word)

(* Every word except the last. *)
let rec drop_last (words : string list) : string list =
  match words with [] | [ _ ] -> [] | word :: rest -> word :: drop_last rest

let undo (game : t) : t =
  match (game.status, game.ladder) with
  | In_progress, _ :: _ :: _ -> { game with ladder = drop_last game.ladder }
  | _ -> game (* Finished, or only the start word is left. *)

(* Waiting on [Solver.best_ladder]. *)
let hint (_ : Dictionary.t) (_ : t) : (t * string) option =
  failwith "Game.hint: not implemented"

let give_up (_ : Dictionary.t) (_ : t) : t =
  failwith "Game.give_up: not implemented"

let score (game : t) : int =
  match game.status with
  | In_progress | Gave_up _ -> 0
  | Won ->
      let steps = List.length game.ladder - 1 in
      let extra_steps = steps - game.puzzle.optimal_steps in
      max 10 (100 - (10 * extra_steps) - (15 * game.hints_used))
