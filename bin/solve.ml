(* The command line solver. Run from the project root:
     dune exec bin/solve.exe -- cold warm
     dune exec bin/solve.exe -- bond loud --lock 2
   It checks the words with Puzzle.custom and solves with Solver, the same as
   the web app. *)

open Word_ladder

let usage = "usage: solve.exe START TARGET [--lock POSITION]"

(* Prints [message] and stops with exit code 1. *)
let fail (message : string) : 'a =
  prerr_endline message;
  exit 1

(* Lowercased and trimmed, like the web app. *)
let clean (word : string) : string = String.lowercase_ascii (String.trim word)

(* The two words and the lock position. The player counts letters from 1,
   Puzzle.custom from 0. *)
let parse_args (args : string list) : string * string * int option =
  match args with
  | [ start; target ] -> (clean start, clean target, None)
  | [ start; target; "--lock"; position ] -> (
      match int_of_string_opt position with
      | Some n when n >= 1 -> (clean start, clean target, Some (n - 1))
      | _ -> fail usage)
  | _ -> fail usage

(* How many shortest ladders join [start] and [target] under [lock]. *)
let count_ladders (dict : Dictionary.t) ~(lock : Ladder.lock option)
    (start : string) (target : string) : int =
  match List.assoc_opt target (Solver.stats_from dict ~lock start) with
  | Some stats -> stats.Solver.ladders
  | None -> 0

(* 1 -> "1 shortest ladder", 6 -> "6 shortest ladders". *)
let shortest_ladders (n : int) : string =
  Printf.sprintf "%d shortest ladder%s" n (if n = 1 then "" else "s")

let () =
  let start, target, lock_position =
    parse_args (List.tl (Array.to_list Sys.argv))
  in
  let dict =
    Dictionary.load_frequencies
      (Dictionary.load "data/words.txt")
      "data/frequency.txt"
  in
  match Puzzle.custom dict ~start ~target ~lock_position with
  | Error message -> fail ("error: " ^ message)
  | Ok puzzle -> (
      let lock = puzzle.lock in
      (* custom already checked that a ladder exists. *)
      match Solver.best_ladder dict ~lock start target with
      | None -> fail "error: no ladder connects these words"
      | Some ladder ->
          print_endline (String.concat " → " ladder);
          let count =
            shortest_ladders (count_ladders dict ~lock start target)
          in
          let steps = List.length ladder - 1 in
          match lock with
          | None -> Printf.printf "%d steps · %s\n" steps count
          | Some { position; _ } ->
              (* Also show how much the lock narrows things down. *)
              let unlocked = count_ladders dict ~lock:None start target in
              Printf.printf
                "%d steps · %s with letter %d locked (%s without the lock)\n"
                steps count (position + 1)
                (shortest_ladders unlocked))
