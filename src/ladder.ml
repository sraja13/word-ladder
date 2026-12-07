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

let string_of_step_error _ =
  failwith "Ladder.string_of_step_error: not implemented"
