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

(* Stubs for now. The interface says what each one will do; they fail rather
   than return a wrong answer, so a caller that reaches one is obvious. *)
let hardness _ _ ~forgiveness:_ = failwith "Puzzle.hardness: not implemented"

let generate ~full:_ ~common:_ _ _ _ =
  failwith "Puzzle.generate: not implemented"

let custom _ ~start:_ ~target:_ ~lock_position:_ =
  failwith "Puzzle.custom: not implemented"
