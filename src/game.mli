(** The state of one game in progress. Games are immutable: every action
    returns a new game. *)

type status =
  | In_progress
  | Won
  | Gave_up of string list  (** A shortest solution from the start word. *)
[@@deriving yojson]

type t = private {
  puzzle : Puzzle.t;  (** The puzzle being played. It never changes. *)
  ladder : string list;
      (** Every word played so far, starting with the start word. *)
  hints_used : int;  (** How many hints the player has asked for. *)
  status : status;  (** Whether the game is ongoing, won, or abandoned. *)
}
[@@deriving yojson]
(** [t] is a game. Its fields are readable, but [private] keeps anyone outside
    this module from building one: {!start} is the only way in, and every
    action returns a new game, so a game can never be in a state the rules did
    not produce. It converts to and from JSON so the browser can store it and
    send it back with each request, which keeps the server stateless. *)

val start : Puzzle.t -> t
(** [start puzzle] is a new game whose ladder is just [puzzle.start]. *)

val current_word : t -> string
(** [current_word game] is the last word of [game.ladder]. *)

val guess : Dictionary.t -> t -> string -> (t, Ladder.step_error) result
(** [guess dict game word] adds [word] to the ladder if it is a legal step
    (see {!Ladder.check_step}). The game becomes [Won] if [word] is the
    target. Guessing in a finished game returns the game unchanged. *)

val undo : t -> t
(** [undo game] removes the last word played. It does nothing if only the
    start word remains or the game is finished. *)

val hint : Dictionary.t -> t -> (t * string) option
(** [hint dict game] is the next word on {!Solver.best_ladder} from the
    current word to the target that respects the puzzle's lock, with [hints_used]
    increased by one. The hinted word is added to the ladder, so a hint can
    win the game. It is [None] if the game is over, or if the current word
    cannot reach the target, in which case the player should undo. *)

val give_up : Dictionary.t -> t -> t
(** [give_up dict game] ends the game, revealing {!Solver.best_ladder} from
    the start word, which respects the puzzle's lock. A finished game is
    returned unchanged. *)

val score : t -> int
(** [score game] is 0 unless [game] is [Won]. Otherwise it starts at 100 and
    loses 10 for each step beyond [optimal_steps] and 15 for each hint, with a
    minimum of 10. *)
