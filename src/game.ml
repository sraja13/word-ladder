(* [Gave_up] holds the revealed solution. *)
type status = In_progress | Won | Gave_up of string list [@@deriving yojson]

(* JSON lets the browser hold the game between requests. *)
type t = {
  puzzle : Puzzle.t; (* Never changes during a game. *)
  ladder : string list; (* Oldest first, so it starts with the start word. *)
  hints_used : int;
  status : status;
}
[@@deriving yojson]

(* A new game holds only the start word. *)
let start (puzzle : Puzzle.t) : t =
  { puzzle; ladder = [ puzzle.start ]; hints_used = 0; status = In_progress }

(* Getters, since [t] is hidden outside this module. *)
let puzzle (game : t) : Puzzle.t = game.puzzle
let ladder (game : t) : string list = game.ladder
let status (game : t) : status = game.status
let hints_used (game : t) : int = game.hints_used

(* Adds [word] to the end, and wins if it is the target. *)
let add_word (game : t) (word : string) : t =
  let status = if word = game.puzzle.target then Won else In_progress in
  { game with ladder = game.ladder @ [ word ]; status }

(* Adds [word] if [Ladder.check_step] allows it, or returns the error. *)
let guess (dict : Dictionary.t) (game : t) (word : string) :
    (t, Ladder.step_error) result =
  match game.status with
  | Won | Gave_up _ -> Ok game (* Finished games ignore guesses. *)
  | In_progress ->
      Ladder.check_step dict ~lock:game.puzzle.lock ~ladder:game.ladder word
      |> Result.map (fun () -> add_word game word)

(* [words] without its last word. *)
let rec drop_last (words : string list) : string list =
  match words with [] | [ _ ] -> [] | word :: rest -> word :: drop_last rest

(* Removes the last word, but never the start word. *)
let undo (game : t) : t =
  match (game.status, game.ladder) with
  | In_progress, _ :: _ :: _ -> { game with ladder = drop_last game.ladder }
  | _ -> game (* Finished, or only the start word is left. *)

(* The last word played. *)
let current_word (game : t) : string =
  List.nth game.ladder (List.length game.ladder - 1)

(* Plays the next best word and counts a hint. [None] if over or stuck. *)
let hint (dict : Dictionary.t) (game : t) : (t * string) option =
  match game.status with
  | Won | Gave_up _ -> None (* Nothing to hint. *)
  | In_progress -> (
      match
        Solver.best_ladder dict ~lock:game.puzzle.lock (current_word game)
          game.puzzle.target
      with
      (* The first word is the current one, so the hint is the second. *)
      | Some (_ :: next :: _) ->
          let game = add_word game next in
          Some ({ game with hints_used = game.hints_used + 1 }, next)
      | _ -> None (* The target can't be reached from here. *))

(* Ends the game and reveals the best ladder from the start word. *)
let give_up (dict : Dictionary.t) (game : t) : t =
  match game.status with
  | Won | Gave_up _ -> game
  | In_progress ->
      let solution =
        Solver.best_ladder dict ~lock:game.puzzle.lock game.puzzle.start
          game.puzzle.target
        |> Option.value ~default:[] (* No ladder exists. *)
      in
      { game with status = Gave_up solution }

(* 0 unless won, else 100 - 10 per extra step - 15 per hint, at least 10. *)
let score (game : t) : int =
  match game.status with
  | In_progress | Gave_up _ -> 0 (* Only wins score. *)
  | Won ->
      let steps = List.length game.ladder - 1 (* The start isn't a step. *) in
      (* Steps beyond the shortest possible ladder. *)
      let extra_steps = steps - game.puzzle.optimal_steps in
      max 10 (100 - (10 * extra_steps) - (15 * game.hints_used))
