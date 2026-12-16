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
   in [0, 1] and the parts are directly comparable.

   Tuned on Dec 13 against 50 generations a level and a mode. Rarity came down
   from 0.2 to 0.1 because it is nearly always zero where it is read: a
   candidate only survives the first familiarity pass if its best ladder is
   all common words, which is an [easiest_weight] of 1.0 and so a rarity of 0.
   It earns its keep on custom puzzles and on the fallback passes, not on the
   puzzles the generator usually returns, and weighting it as though it
   discriminated between them only flattened the three that do. The 0.1 went
   to the step count and to forgiveness, and the visible effect is that a Hard
   puzzle now comes out at 7 steps where it used to come out at 6.

   Note that these ratings are not comparable across levels, by construction:
   the step part measures where a puzzle falls in its own band, so a Hard
   puzzle at 6 steps and an Easy one at 3 both score 0 on it. What makes Hard
   harder than Easy is the band and the word length, not this number. *)
let step_weight = 0.3
let scarcity_weight = 0.3
let rarity_weight = 0.1
let forgiveness_weight = 0.3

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
  (* Steps: (distance - low) / (high - low). cold->warm (4 - 4) / 2 = 0 *)
  let steps =
    clamp01 (float_of_int (stats.distance - low) /. float_of_int (high - low))
  in
  (* Choice is what makes a puzzle easy: the more weighted shortest ladders
     there are, the likelier the player is to stumble onto one. The reciprocal
     turns "more is easier" into a bounded measure of scarcity, and it falls
     away steeply at first and then slowly, which is the right shape here --
     the difference between one ladder and two matters far more than the
     difference between nine and ten. *)
  (* Scarcity: 1 / (1 + weighted_ladders). cold->warm 1 / 4.9 = 0.20 *)
  let scarcity = clamp01 (1. /. (1. +. stats.weighted_ladders)) in
  (* If even the best shortest ladder needs a rare word, the puzzle is hard
     however much choice it offers. [easiest_weight] is already in (0, 1]. *)
  (* Rarity: 1 - easiest_weight. cold->warm 1 - 1.0 = 0 *)
  let rarity = clamp01 (1. -. stats.easiest_weight) in
  let rated = (step_weight *. steps) +. (scarcity_weight *. scarcity)
              +. (rarity_weight *. rarity) in
  (* Unforgiving: 1 - forgiveness. cold->warm 1 - 0.11 = 0.89, so
     hardness = 0.3*0 + 0.3*0.20 + 0.1*0 + 0.3*0.89 ~ 0.33 *)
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

(* The familiarity floors to ask for, in order, and how many start words each
   gets: 1.0 is every word on the best ladder common, 0.4 admits one uncommon
   word, 0.1 two, and 0. takes what there is. Asking by degrees is what a
   locked five-letter puzzle needs -- its ladders are long, and one unfamiliar
   word in nine is a far smaller fault than spending the whole budget asking
   for perfection, failing, and then accepting anything.

   Locked mode can afford to ask far more often, because a start that cannot
   clear the floor costs it almost nothing: the locked search runs in under
   2 ms on a graph the lock has thinned out, and the unlocked search that
   costs twenty is skipped on exactly those starts. In classic mode every
   start pays the full search whether it clears the floor or not, so the same
   budget there turned a rare unlucky Hard puzzle into a second and a half.
   The numbers below are where 60 generations a level and a mode put the
   odd-word count as low as it would go without a worst case over the design
   doc's 200 ms. *)
let familiarity_passes = function
  | Classic -> [ (1.0, 25); (0.4, 8); (0.1, 4); (0., 3) ]
  | Locked_letter -> [ (1.0, 60); (0.4, 15); (0.1, 8); (0., 4) ]

(* The level a slider setting falls in, which sets the word length and the
   step range: the bottom third is Easy, the middle third Medium and the top
   third Hard. The old buttons are 0, 0.5 and 1. *)
let difficulty_of_rating rating =
  if rating < 1. /. 3. then Easy else if rating < 2. /. 3. then Medium else Hard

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

(* Where [rating] falls within its own third, from 0 to 1: 0.34 is the
   bottom of Medium and 0.66 the top. Each level only makes puzzles in part of
   the [hardness] scale, so aiming at [rating] itself left Easy always picking
   its easiest candidate and Hard its hardest. Stretching each third over the
   whole scale is what lets the slider move the puzzle within a level. *)
let aim_within_level rating =
  let level =
    match difficulty_of_rating rating with
    | Easy -> 0.
    | Medium -> 1.
    | Hard -> 2.
  in
  clamp01 ((rating *. 3.) -. level)

let generate ~full ~common rating mode rng =
  (* The level sets the word length and the step range; the place within it
     is the [hardness] to aim at, 0 taking the easiest candidate rated and 1
     the hardest. The old buttons, 0, 0.5 and 1, aim at 0, 0.5 and 1. *)
  let rating = clamp01 rating in
  let difficulty = difficulty_of_rating rating in
  let aim = aim_within_level rating in
  let length = word_length difficulty in
  let low, high = step_range difficulty in
  let starts = Dictionary.words_of_length common length in
  (* One start word: pick a lock if the mode calls for one, rate the targets
     it reaches, and give back the best candidate, or [None] to try another
     start. *)
  let attempt ~familiarity_floor start =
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
       thousands of candidates. It is forced only from the [Locked_letter]
       branch below, so classic mode never runs this search at all, and [lazy]
       keeps locked mode from paying for it on a start whose locked search
       turned up nothing to compare -- which is most of them, since the lock
       is what makes candidates scarce. That search costs twenty times the
       locked one, so skipping it is most of what makes a locked puzzle
       quick. *)
    let unlocked =
      lazy
        (Solver.stats_from full ~lock:None start
        |> List.to_seq |> Lookup.of_seq)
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
          match Lookup.find_opt target (Lazy.force unlocked) with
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
    (* Nothing here clears the familiarity floor, so no arrangement of the
       lock preference below could save this start: the preference only ever
       narrows what follows. Checking first is what keeps the unlocked search
       from being paid on a doomed start, and on a locked five-letter graph
       that is most of them -- the locked search costs under 2 ms and the
       unlocked one twenty, so the wasted twenty was the whole cost of
       generating a Hard locked puzzle. The order of the two filters is
       unchanged; only the starts that were going to fail either way leave
       early. *)
    let worth_comparing =
      List.exists
        (fun (_, (s : Solver.stats)) -> s.easiest_weight >= familiarity_floor)
        candidates
    in
    let candidates =
      if not worth_comparing then []
      else
        match List.partition (fun (t, s) -> lock_bites t s) candidates with
        | [], untouched -> untouched
        | biting, _ -> biting
    in
    (* [easiest_weight] is the product of the familiarity of the words on the
       best ladder, so 1.0 means every one of them is common and the player
       will never be shown an odd word by a hint or a solution. That is what
       to want, and on a locked five-letter graph it is often not on offer:
       the pass system below asks for it first and then settles. This comes
       after the lock preference so it never trades a biting lock for a dull
       one; if nothing is left, the next start is tried. *)
    let candidates =
      List.filter
        (fun (_, (s : Solver.stats)) -> s.easiest_weight >= familiarity_floor)
        candidates
    in
    (* Which candidates are worth a `forgiveness` search, since only a few get
       one. Shuffling first is what stops one start word from always yielding
       the same puzzle; sorting the shuffle by step count then spends the
       three searches near the step count this level is aiming at, and leaves
       the shuffle to break ties, since OCaml's sort is stable.

       Without this the step count is not really chosen at all: it is whatever
       the filters happen to leave most of, which is the bottom of the band,
       because short ladders are likelier to be all-common than long ones. A
       Hard puzzle came out at 6 steps far more often than at 9, and its
       rating came out below a Medium one's. The step count is the one measure
       already known for every candidate, so it costs nothing to choose on. *)
    let step_aim =
      float_of_int low +. (aim *. float_of_int (high - low))
    in
    let toward_aim (_, (s : Solver.stats)) =
      Float.abs (float_of_int s.distance -. step_aim)
    in
    (* Nearest the aim, and anything within one step of nearest. Sorting
       strictly by the aim and taking the first three pins a level to a single
       step count -- every Easy puzzle 3 steps, every Medium one 5 -- because
       the nearest candidates are always there to be found. A step of slack
       keeps the pull toward the aim and gives back the variety: what it
       excludes is the bottom of the band, which is what used to be chosen by
       default. *)
    let rated =
      let shuffled = shuffle rng candidates in
      let nearest =
        List.fold_left
          (fun best c -> Float.min best (toward_aim c))
          infinity shuffled
      in
      List.filter (fun c -> toward_aim c <= nearest +. 1.) shuffled
      |> take rated_candidates
      |> List.map (fun (target, s) ->
             let forgiveness = Solver.forgiveness full ~lock start target in
             (target, s, hardness difficulty s ~forgiveness))
    in
    (* Ties go to the candidate already chosen, and the list was shuffled, so
       a tie is broken at random rather than alphabetically. *)
    let closer (((_, _, chosen) as best) : string * Solver.stats * float)
        ((_, _, rating) as candidate) =
      if Float.abs (chosen -. aim) <= Float.abs (rating -. aim) then best
      else candidate
    in
    match rated with
    | [] -> None
    | first :: rest ->
        let target, (s : Solver.stats), _ = List.fold_left closer first rest in
        Some { start; target; difficulty; optimal_steps = s.distance; lock }
  in
  let rec try_starts ~familiarity_floor n =
    if n <= 0 then None
    else
      match random_element rng starts with
      (* No words of this length in [common] at all, so no number of further
         tries would help. *)
      | None -> None
      | Some start -> (
          match attempt ~familiarity_floor start with
          | Some puzzle -> Some puzzle
          | None -> try_starts ~familiarity_floor (n - 1))
  in
  (* Ask for an all-common ladder first and settle by degrees, rather than
     once: 1.0 is every word common, 0.4 admits a single uncommon word, and 0.
     takes whatever there is. The middle tier is what a locked five-letter
     puzzle usually needs -- its ladders are long, and one unfamiliar word in
     nine is a far smaller fault than the alternative, which was to spend the
     whole budget asking for perfection, fail, and then accept anything.

     Each tier gets its own share of the tries rather than the whole budget,
     so settling is quick when it is going to happen at all. The total is a
     little over one pass of the old budget, and the time it costs when the
     first tier does succeed is unchanged. *)
  let rec passes = function
    | [] -> None
    | (floor, tries) :: rest -> (
        match try_starts ~familiarity_floor:floor tries with
        | Some puzzle -> Some puzzle
        | None -> passes rest)
  in
  passes (familiarity_passes mode)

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
