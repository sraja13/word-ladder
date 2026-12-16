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
  (* [seen] is whether a difference has already been found. Returning false at
     the second one stops the walk there, so a long pair that differs early
     costs no more than a short one. *)
  let rec differs_once position ~seen =
    if position = String.length a then seen
    else if Char.equal a.[position] b.[position] then
      differs_once (position + 1) ~seen
    else if seen then false
    else differs_once (position + 1) ~seen:true
  in
  differs_once 0 ~seen:false

let respects_lock ~lock word =
  match lock with
  | None -> true
  | Some { position; letter } ->
      position >= 0
      && position < String.length word
      && Char.equal word.[position] letter

(* The rules are checked in the order the step_error constructors are listed,
   which is the order the interface promises. The order matters: a wrong length
   is reported as Wrong_length rather than falling through to
   Not_one_letter_apart, which would be true of it as well but says less. *)
let check_step dict ~lock ~ladder guess =
  let previous =
    match List.rev ladder with
    | previous :: _ -> previous
    | [] -> invalid_arg "Ladder.check_step: the ladder must not be empty"
  in
  if not (Dictionary.mem dict guess) then Error (Not_a_word guess)
  else if String.length guess <> String.length previous then
    Error (Wrong_length (guess, String.length previous))
  else if not (one_letter_apart guess previous) then
    Error (Not_one_letter_apart (guess, previous))
  else
    match lock with
    (* respects_lock is true whenever there is no lock, so a guess that breaks
       one always has a lock to name in the error. *)
    | Some l when not (respects_lock ~lock guess) ->
        Error (Changes_locked_letter (guess, l))
    | _ ->
        if List.mem guess ladder then Error (Already_used guess) else Ok ()

(* Every word after the first is put through check_step against the words
   before it, so a ladder is valid exactly when the game could have built it
   one accepted guess at a time. Rebuilding the prefix with an append is
   quadratic, but check_step already scans the prefix for repeats, so it costs
   nothing on top, and ladders are a handful of words long. *)
let is_valid dict ~lock ladder =
  let rec steps prefix = function
    | [] -> true
    | guess :: rest -> (
        match check_step dict ~lock ~ladder:prefix guess with
        | Ok () -> steps (prefix @ [ guess ]) rest
        | Error _ -> false)
  in
  match ladder with
  | [] -> false
  (* The first word is only held to the lock. It is the puzzle's start word,
     which the puzzle itself guarantees is a word of the right length, and the
     interface defines a one word ladder as valid when it respects the lock. *)
  | first :: rest -> respects_lock ~lock first && steps [ first ] rest

(* Messages are shown to the player as they are. They deliberately name no
   position: the design keeps the 0 based positions OCaml uses and the 1 based
   ones people read in exactly two converting places, Api and bin/solve.ml,
   and a number here would be a third. The locked letter is named instead,
   which is what the player needs to fix the guess. *)
let string_of_step_error = function
  | Not_a_word word -> Printf.sprintf "%S is not a word" word
  | Wrong_length (word, length) ->
      Printf.sprintf "%S must have %d letters" word length
  | Not_one_letter_apart (word, previous) ->
      Printf.sprintf "%S changes more than one letter from %S" word previous
  | Changes_locked_letter (word, { letter; _ }) ->
      Printf.sprintf "%S changes the locked letter %S" word (String.make 1 letter)
  | Already_used word -> Printf.sprintf "%S is already in your ladder" word
