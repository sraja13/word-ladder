type difficulty = Easy | Medium | Hard [@@deriving yojson]
type mode = Classic | Locked_letter [@@deriving yojson]

type t = {
  start : string;
  target : string;
  difficulty : difficulty;
  optimal_steps : int;
  lock : Ladder.lock option;
}
[@@deriving yojson]

(* Longer words have more neighbors in the three to five letter range, so
   length alone already makes a puzzle harder to see through. *)
let word_length = function Easy -> 3 | Medium -> 4 | Hard -> 5

(* Inclusive ranges. They are allowed to touch at 4 and at 6: a puzzle of
   four steps can be Easy or Medium, and which one it is depends on the
   structure measures in `hardness`, not on the step count alone. *)
let step_range = function Easy -> (3, 4) | Medium -> (4, 6) | Hard -> (6, 9)

module Lookup = Map.Make (String)

(* ------------------------------------------------------------------ *)
(* hardness                                                           *)
(* ------------------------------------------------------------------ *)

(* The weights of the four parts of the rating. They sum to 1, so a rating is
   in [0, 1] and the parts are directly comparable: scarcity of choice counts
   most, then the step count and how punishing a wrong move is, then rarity.
   These are the first version the design doc asks for, to be tuned on Dec 14
   by playing generated puzzles; the shape of the rating is the part meant to
   last, and the four numbers are the part meant to move. *)
let step_weight = 0.25
let scarcity_weight = 0.3
let rarity_weight = 0.2
let forgiveness_weight = 0.25

let clamp01 x = Float.max 0. (Float.min 1. x)

(* Every part is mapped into [0, 1] with 1 meaning harder, which is what lets
   them be averaged at all: the three measures arrive on quite different
   scales, one a weighted count that grows without bound and two already in
   (0, 1]. *)
let hardness difficulty (stats : Solver.stats) ~forgiveness =
  let low, high = step_range difficulty in
  (* Where the step count falls in the band this difficulty allows, so a
     puzzle at the top of its band rates as the hard end of its own level. No
     band has [low = high], so the division is safe. A custom puzzle can sit
     outside every band, which is what the clamp is for. *)
  let steps =
    clamp01 (float_of_int (stats.distance - low) /. float_of_int (high - low))
  in
  (* Choice is what makes a puzzle easy: the more weighted shortest ladders
     there are, the likelier the player is to stumble onto one. The reciprocal
     turns "more is easier" into a bounded measure of scarcity, and it falls
     away steeply at first and then slowly, which is the right shape here --
     the difference between one ladder and two matters far more than the
     difference between nine and ten. *)
  let scarcity = clamp01 (1. /. (1. +. stats.weighted_ladders)) in
  (* If even the best shortest ladder needs a rare word, the puzzle is hard
     however much choice it offers. [easiest_weight] is already in (0, 1]. *)
  let rarity = clamp01 (1. -. stats.easiest_weight) in
  let rated = (step_weight *. steps) +. (scarcity_weight *. scarcity)
              +. (rarity_weight *. rarity) in
  match forgiveness with
  | Some f -> rated +. (forgiveness_weight *. clamp01 (1. -. f))
  | None ->
      (* Not computed for this candidate, so the other three carry the whole
         rating. Dividing by their weights is what keeps the scale the same as
         a four-part rating's: leaving the sum as it stands would quietly rate
         every unmeasured candidate easier than every measured one, and the
         generator compares the two against each other. *)
      rated /. (step_weight +. scarcity_weight +. rarity_weight)

(* ------------------------------------------------------------------ *)
(* generate                                                           *)
(* ------------------------------------------------------------------ *)

(* How many start words to try before giving up, and how many of one start's
   candidate targets to rate. The second number is the one that costs:
   `forgiveness` is a search apiece, the design doc budgets 200 ms for a
   puzzle, and one search over the five-letter words runs in under 50 ms. So
   three candidates and the one `stats_from` search is the budget, near
   enough. The first number is cheap by comparison, since a start that fails
   usually fails on the filter rather than on a search. *)
let max_starts = 40
let rated_candidates = 3

(* What the generator aims at on the [0, 1] hardness scale: Easy takes the
   easiest candidate it rated, Hard the hardest, Medium the most middling.
   Aiming at a point rather than clearing a threshold is what makes Medium
   expressible at all. *)
let target_hardness = function Easy -> 0. | Medium -> 0.5 | Hard -> 1.

let random_element rng = function
  | [] -> None
  | words -> Some (List.nth words (Random.State.int rng (List.length words)))

(* A random key apiece and a sort. Fisher-Yates would want an array, and the
   lists here are short. *)
let shuffle rng words =
  List.map (fun word -> (Random.State.bits rng, word)) words
  |> List.sort (fun (a, _) (b, _) -> Int.compare a b)
  |> List.map snd

let rec take n = function
  | x :: rest when n > 0 -> x :: take (n - 1) rest
  | _ -> []

let generate ~full ~common difficulty mode rng =
  let length = word_length difficulty in
  let low, high = step_range difficulty in
  let starts = Dictionary.words_of_length common length in
  let aim = target_hardness difficulty in
  (* One start word: pick a lock if the mode calls for one, rate the targets
     it reaches, and give back the best candidate, or [None] to try another
     start. *)
  let attempt ~common_only start =
    let lock =
      match mode with
      | Classic -> None
      | Locked_letter ->
          (* The letter is taken from [start], so [start] always respects its
             own lock and the search from it is never empty on the spot. The
             position is what varies. *)
          let position = Random.State.int rng length in
          Some { Ladder.position; letter = start.[position] }
    in
    (* The one search that rates every candidate target at once. *)
    let stats = Solver.stats_from full ~lock start in
    (* The same search without the lock, for the comparison below. A map and
       not an assoc list: this is looked up once per candidate, and there are
       thousands of candidates. Classic mode never builds it. *)
    let unlocked =
      match mode with
      | Classic -> Lookup.empty
      | Locked_letter ->
          Solver.stats_from full ~lock:None start
          |> List.to_seq |> Lookup.of_seq
    in
    (* The point of locked letter mode is that the rule costs the player
       something. A target the lock pushes further away, or leaves fewer
       shortest ladders to, is one where it bites; a target it leaves
       untouched would make the same puzzle as classic mode with a box drawn
       on it. *)
    let lock_bites target (s : Solver.stats) =
      match mode with
      | Classic -> true
      | Locked_letter -> (
          match Lookup.find_opt target unlocked with
          | None -> false
          | Some (plain : Solver.stats) ->
              s.distance > plain.distance || s.ladders < plain.ladders)
    in
    let candidates =
      List.filter
        (fun (target, (s : Solver.stats)) ->
          (not (String.equal target start))
          && s.distance >= low
          && s.distance <= high
          && Dictionary.mem common target)
        stats
    in
    (* A preference and not a requirement, which is what the interface says.
       Locked three-letter puzzles are the case that needs the distinction: a
       lock leaves a 3-letter word only two positions to move in, so the
       locked graph is sparse enough that a start often reaches nothing at an
       allowed distance that the lock also bites on. Treating the preference
       as a filter made the generator give up on about one Easy locked puzzle
       in twenty. Falling back to the targets the lock leaves alone yields a
       duller puzzle, which is still better than no puzzle. *)
    let candidates =
      match List.partition (fun (t, s) -> lock_bites t s) candidates with
      | [], untouched -> untouched
      | biting, _ -> biting
    in
    (* An easiest weight of 1.0 means some shortest ladder uses only common
       words, so hints and solutions won't use odd words. This comes after
       the lock preference so it never trades a biting lock for a dull one;
       if nothing is left, the next start is tried. *)
    let candidates =
      if common_only then
        List.filter
          (fun (_, (s : Solver.stats)) -> s.easiest_weight >= 1.)
          candidates
      else candidates
    in
    (* Only a few candidates get a `forgiveness` search. Shuffling first is
       what stops one start word from always yielding the same puzzle. *)
    let rated =
      take rated_candidates (shuffle rng candidates)
      |> List.map (fun (target, s) ->
             let forgiveness = Solver.forgiveness full ~lock start target in
             (target, s, hardness difficulty s ~forgiveness))
    in
    (* Ties go to the candidate already chosen, and the list was shuffled, so
       a tie is broken at random rather than alphabetically. *)
    let closer best (target, s, rating) =
      match best with
      | Some (_, _, chosen)
        when Float.abs (chosen -. aim) <= Float.abs (rating -. aim) ->
          best
      | _ -> Some (target, s, rating)
    in
    match List.fold_left closer None rated with
    | None -> None
    | Some (target, (s : Solver.stats), _) ->
        Some { start; target; difficulty; optimal_steps = s.distance; lock }
  in
  let rec try_starts ~common_only n =
    if n <= 0 then None
    else
      match random_element rng starts with
      (* No words of this length in [common] at all, so no number of further
         tries would help. *)
      | None -> None
      | Some start -> (
          match attempt ~common_only start with
          | Some puzzle -> Some puzzle
          | None -> try_starts ~common_only (n - 1))
  in
  (* Look for a puzzle whose ladder uses only common words first. If none
     turns up, any puzzle is better than none. *)
  match try_starts ~common_only:true max_starts with
  | Some puzzle -> Some puzzle
  | None -> try_starts ~common_only:false max_starts

(* ------------------------------------------------------------------ *)
(* custom                                                             *)
(* ------------------------------------------------------------------ *)

(* The player's numbering, for messages only. Positions count from 0 in
   OCaml and from 1 for people; `Api` and `bin/solve.ml` convert the position
   itself, and this converts it back for the one place a message names it. *)
let letter_number position = string_of_int (position + 1)

(* The step ranges overlap at 4 and at 6, so a step count alone cannot always
   say which level a puzzle would have been generated as; the upper bound of
   each range decides. A custom puzzle is also free to fall outside every
   range, which is why this is total and has no range check. *)
let difficulty_of_steps steps =
  if steps <= snd (step_range Easy) then Easy
  else if steps <= snd (step_range Medium) then Medium
  else Hard

let custom dict ~start ~target ~lock_position =
  let ( let* ) = Result.bind in
  let require condition message = if condition then Ok () else Error message in
  (* In the order the player would want to hear about them: whether the words
     are words at all, then whether they can be laddered in principle, then
     the lock, then whether a ladder actually exists. *)
  let* () =
    require (Dictionary.mem dict start)
      (Printf.sprintf "%S is not a word" start)
  in
  let* () =
    require (Dictionary.mem dict target)
      (Printf.sprintf "%S is not a word" target)
  in
  let* () =
    require
      (String.length start = String.length target)
      "words must be the same length"
  in
  let* lock =
    match lock_position with
    | None -> Ok None
    | Some position ->
        (* The interface does not list an out-of-range position as an error,
           so this message is not from the design doc. It beats indexing past
           the end of [start] on the line below. *)
        let* () =
          require
            (position >= 0 && position < String.length start)
            (Printf.sprintf "%S has no letter %s" start
               (letter_number position))
        in
        let lock = { Ladder.position; letter = start.[position] } in
        let* () =
          require
            (Ladder.respects_lock ~lock:(Some lock) target)
            (Printf.sprintf "%S and %S don't share letter %s" start target
               (letter_number position))
        in
        Ok (Some lock)
  in
  match Solver.distance dict ~lock start target with
  | Some optimal_steps ->
      Ok
        {
          start;
          target;
          difficulty = difficulty_of_steps optimal_steps;
          optimal_steps;
          lock;
        }
  | None ->
      (* Two messages, because the lock changes what the player should do
         about it: without one the words simply do not connect, and with one
         they might well connect except for the rule. *)
      Error
        (match lock_position with
        | Some position ->
            Printf.sprintf
              "no ladder connects these words without changing letter %s"
              (letter_number position)
        | None -> Printf.sprintf "%S and %S can't be connected" start target)
