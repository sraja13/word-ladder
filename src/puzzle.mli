(** Puzzles: a start word, a target word, and how hard it is. *)

type difficulty = Easy | Medium | Hard [@@deriving yojson]

type mode = Classic | Locked_letter [@@deriving yojson]

type t = {
  start : string;
  target : string;
  difficulty : difficulty;
  optimal_steps : int;  (** Steps in a shortest solution under [lock]. *)
  lock : Ladder.lock option;  (** [None] in classic mode. *)
}
[@@deriving yojson]

val word_length : difficulty -> int
(** [word_length d] is the length of words used at difficulty [d]: 3 for
    [Easy], 4 for [Medium], 5 for [Hard]. *)

val step_range : difficulty -> int * int
(** [step_range d] is the inclusive range of [optimal_steps] allowed at
    difficulty [d]: 3-4 for [Easy], 4-6 for [Medium], 6-9 for [Hard]. *)

val difficulty_of_rating : float -> difficulty
(** [difficulty_of_rating r] is the level a difficulty setting [r] in [0, 1]
    falls in: [Easy] below 1/3, [Medium] below 2/3, and [Hard] from there up.
    The level sets the word length and the step range. *)

val hardness : difficulty -> Solver.stats -> forgiveness:float option -> float
(** [hardness d stats ~forgiveness] rates a candidate puzzle, higher meaning
    harder. Fewer weighted shortest ladders, a lower [easiest_weight] and a
    lower [forgiveness] all make it harder. [None] for [forgiveness] means it
    was not computed for this candidate and is left out. The weights of the
    three measures are tuned by play-testing. *)

val generate :
  full:Dictionary.t ->
  common:Dictionary.t ->
  float ->
  mode ->
  Random.State.t ->
  t option
(** [generate ~full ~common rating mode rng] is a random puzzle for the
    difficulty setting [rating], from 0 (easiest) to 1 (hardest); values
    outside [0, 1] are clamped. Its level is [difficulty_of_rating rating].
    The start and target come from [common], and the shortest solution,
    searched over [full], is within the level's {!step_range}. It picks a
    random start word, runs {!Solver.stats_from} once, keeps the targets at an
    allowed distance, computes {!Solver.forgiveness} for a few of them, and
    picks the one whose {!hardness} is closest to where [rating] falls within
    its level's third of the slider: the bottom of a third takes the easiest
    candidate and the top the hardest. It retries with a new start a bounded
    number of times.

    In [Locked_letter] mode it also picks a random position to lock, runs the
    searches under that lock, and prefers targets where the lock makes the
    shortest solution longer or leaves fewer shortest ladders than without it.
    It is [None] if no puzzle is found. *)

val custom :
  Dictionary.t ->
  start:string ->
  target:string ->
  lock_position:int option ->
  (t, string) result
(** [custom dict ~start ~target ~lock_position] is a puzzle chosen by the
    player, locking [start]'s letter at [lock_position] (counting from 0, like
    {!Ladder.lock}) if one is given. [dict] is the full word list. It is
    an error message if either word is not in [dict], the lengths differ,
    [target] does not share the locked letter, or no ladder connects them under
    the lock. Its difficulty is inferred from [optimal_steps]. *)
