type lock = { position : int; letter : char } [@@deriving yojson]

type step_error =
  | Not_a_word of string
  | Wrong_length of string * int
  | Not_one_letter_apart of string * string
  | Changes_locked_letter of string * lock
  | Already_used of string
[@@deriving yojson]

let one_letter_apart a b =
  String.length a = String.length b
  &&
  let length = String.length a in
  (* Stops as soon as a second difference turns up, so a long pair that
     differs early costs no more than a short one. *)
  let rec count position differences =
    if differences > 1 || position = length then differences
    else
      count (position + 1)
        (if a.[position] = b.[position] then differences else differences + 1)
  in
  count 0 0 = 1

let respects_lock ~lock word =
  match lock with
  | None -> true
  | Some { position; letter } ->
      position >= 0
      && position < String.length word
      && Char.equal word.[position] letter

let check_step _ ~lock:_ ~ladder:_ _ =
  failwith "Ladder.check_step: not implemented"

let is_valid _ ~lock:_ _ = failwith "Ladder.is_valid: not implemented"

(* Messages are shown to the player as they are. They deliberately name no
   position: the design keeps the 0 based positions OCaml uses and the 1 based
   ones people read in exactly two converting places, Api and bin/solve.ml,
   and a number here would be a third. The locked letter is named instead,
   which is what the player needs to fix the guess. *)
let string_of_step_error = function
  | Not_a_word word -> Printf.sprintf "%S is not a word" word
  | Wrong_length (word, length) ->
      Printf.sprintf "%S does not have %d letters" word length
  | Not_one_letter_apart (word, previous) ->
      Printf.sprintf "%S is not one letter from %S" word previous
  | Changes_locked_letter (word, { letter; _ }) ->
      Printf.sprintf "%S does not keep the locked letter %c" word letter
  | Already_used word -> Printf.sprintf "%S is already in your ladder" word
