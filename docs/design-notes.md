# Design notes

The reasoning behind the representations, kept out of the
[Readme](../Readme.md) so that it stays short.

## How each thing is represented

| Thing | Representation | Abstract? |
|---|---|---|
| A word | `string`, lowercase a-z, enforced at `Dictionary.of_words` | - |
| A ladder | `string list`, start word first | no |
| The dictionary | `Dictionary.t`: word set, pattern buckets, frequency counts | **yes** |
| The graph | nothing - a `string -> string list` function | - |
| The lock | `{ position : int; letter : char }`; `lock option`, `None` = classic | no |
| A rule violation | `step_error` variant carrying the offending words | no |
| A puzzle | `Puzzle.t` record: start, target, difficulty, optimal_steps, lock | no |
| Difficulty measures | `Solver.stats` record of four numbers | no |
| A game | `Game.t`, a `private` record; every action returns a new one | **read-only** |
| Game outcome | `In_progress \| Won \| Gave_up of string list` | no |

Four decisions run through that table.

**Hide internals exactly where they should stay free to change.**
`Dictionary.t` is abstract because the pattern index is an implementation
detail: neighbour caching could be added later without the interface moving.
`Game.t` is `private` instead, which is the weaker thing it actually needs —
its fields are readable, so `Api` can serialise a game without six accessors,
but nobody outside the module can build one, so a game can never be in a
state the rules did not produce. Everything else is a plain record, because
for a puzzle or a stats block the fields *are* the meaning.

**`option` where there is one way to fail, `result` where the player must be
told.** `Solver.shortest_ladder` returns `option`: either a ladder exists or
it doesn't. `Game.guess` returns `(t, Ladder.step_error) result`, because a
rejected guess has to explain itself.

**Errors are data, not prose.** `step_error` carries the word and the rule it
broke; `string_of_step_error` turns it into English *separately*. So `Api` can
send a code, tests can pattern-match, and the wording can change without
touching the logic.

**One source of truth for the mode.** `Puzzle.t` stores `lock : lock option`
and has no `mode` field. "Is this locked-letter mode?" has exactly one answer,
`lock <> None`. A `mode` field beside `lock` would be two things that could
disagree.

## Decisions we made knowingly

Four places where we chose the simpler representation over the safer one, on
purpose:

**A ladder is an unprotected `string list`.** Nothing in the type system stops
`["cold"; "zebra"]` being passed around. An abstract `Ladder.t` with a smart
constructor would make invalid ladders unrepresentable, but it would force
conversions at every boundary — including JSON, where a ladder is just an
array of strings. We validate at the boundary instead: `check_step` runs on
every guess, and QCheck tests assert that every ladder the solver returns is
one `Ladder.is_valid` accepts, starts at the start word, ends at the target,
and keeps the locked letter where it was.

**`Puzzle.custom` returns `(t, string) result`** — a prose error, where
everywhere else errors are structured data. It is the one inconsistency we
know about. It is survivable because `custom` is reached from exactly one
place, but a `custom_error` variant would be more in keeping.

**`lock.letter` duplicates `start.[position]`.** The letter is derivable from
the puzzle's start word, so storing it is a denormalisation; it buys
`respects_lock` the ability to work on a word alone, without being handed the
puzzle. The invariant that the two agree is maintained by `generate` and
`custom`, and is not enforced by the type.

**`distances_from` and `stats_from` return assoc lists.** A `Map` would be
faster to look up but would destroy the "nearest first" order that
`generate` iterates in. The order is worth more than the lookup, so callers
should **fold over the list once** rather than call `List.assoc` per word —
with 3,000 words the latter is quadratic.

## The general library: `src/search/`

`Search.Bfs` is a separate dune library with **no dependencies at all**:

```
(library
 (name search))
```

It cannot see `Dictionary`, so it cannot know what a word is. That is enforced
by the build rather than by discipline.

A graph is not a data structure here. It is a function:

```ocaml
type neighbors = Node.t -> Node.t list
```

The graph is never built. Nodes are explored as the search reaches them, and
the search holds only a `Map` of what it has already seen, which it throws
away when it returns. One search costs O((V + E) log V).

### Summarising all shortest paths at once

`Paths` is a functor over a **semiring**: a type with `zero`, `one`, `plus`
and `times`. When the search takes a step it combines with `times`; when two
shortest paths meet at the same node it combines with `plus`. Choosing the
semiring chooses what gets computed:

| Semiring | `plus` | `times` | A node's value |
|---|---|---|---|
| `Count` | `+` | `*` | how many shortest paths reach it |
| `Sum_product` | `+.` | `*.` | the weighted number of shortest paths |
| `Max_product` | `max` | `*.` | the weight of its best single path |
| `Product(A)(B)` | both | both | A's answer and B's, from one search |

The laws the interface demands — `plus` associative and commutative, `times`
associative and distributing over `plus` — are what make the result
independent of the order the search happens to find paths in. Which path
reaches a node first depends on how the neighbour list is sorted, so without
those laws a puzzle's difficulty could change with the dictionary's ordering.
`test/test_bfs.ml` checks all four laws on every semiring for that reason.

### On a graph that isn't words

[`example/maze/maze.ml`](../example/maze/maze.ml) solves a 4x4 grid maze with
the same library. Nodes are `(row, column)` pairs and the walls live in the
neighbour function:

```ocaml
module Maze = Search.Bfs.Make (struct
  type t = int * int

  let compare = compare
end)

let size = 4
let walls = [ (1, 1); (1, 2); (2, 1) ]

(* The graph is this function. Nothing else describes the maze. *)
let neighbors (row, col) =
  [ (row - 1, col); (row + 1, col); (row, col - 1); (row, col + 1) ]
  |> List.filter (fun (r, c) ->
         r >= 0 && r < size && c >= 0 && c < size
         && not (List.mem (r, c) walls))
```

```
$ dune exec example/maze/maze.exe
(0,0) -> (1,0) -> (2,0) -> (3,0) -> (3,1) -> (3,2) -> (3,3)
```

Six steps, around the walls. Not a line of the library changed.

## The dictionary index: how the bucket union works

A word's neighbours are the dictionary words differing from it in exactly one
position. The obvious way is to compare against every word, which is O(n) per
lookup — and the BFS does one lookup per word it reaches, so that cost lands
in the inner loop of everything.

Instead, each word of length L is filed under **L patterns**, one per
position, with the letter at that position taken out. A pattern is a record
of the part before the gap and the part after it,
`{ before : string; after : string }`, so `cold` goes under four keys:

```
("", "old")    ("c", "ld")    ("co", "d")    ("col", "")
```

The index is an immutable `Map` from pattern to word list. Building it is one
pass over the word list, O(n · L log n).

To find the neighbours of `cold`, look up its four own patterns and take the
union. From `data/words.txt`:

| Pattern | Bucket |
|---|---|
| `("", "old")` | bold **cold** fold gold hold mold sold told wold |
| `("c", "ld")` | **cold** |
| `("co", "d")` | coed **cold** cord |
| `("col", "")` | cola **cold** cole cols colt coly |

Union, minus `cold` itself: **15 neighbours from 4 map lookups**, instead of
3,862 string comparisons against every four-letter word.

Three things make this work:

**Sharing a pattern is the same thing as being one letter apart.** If two
words appear in the bucket for position *i*, they agree everywhere except
possibly at *i* — so they differ in one position, or none.

**No duplicates are possible, so the union needs no deduplication.** Suppose
some word `b` appeared in two of `cold`'s buckets, at positions *i* and *j*.
Then `b` agrees with `cold` everywhere except possibly *i*, and also
everywhere except possibly *j* — so it agrees everywhere, and `b` *is* `cold`.
Any word other than `cold` appears in exactly one of the four buckets. That is
why the only thing to remove is the word itself, which appears in all L.

**Lengths can never collide.** A pattern's two parts add up to one less than
the word's length, so `("col", "")` and `("cold", "")` are different keys.
Words of different lengths are never neighbours, which is exactly the rule a
ladder needs.

A lookup is O(L log n + k) for k neighbours — L map lookups plus the cost of
the results. The word itself does not have to be in the dictionary, which is
what lets `Solver` search from a word the player typed.

### Why the graph is implicit

We considered three representations:

| | Stores | Lookup | Locked-letter mode |
|---|---|---|---|
| A. Compare against every word | nothing | O(n · L), too slow | easy |
| B. Precompute every edge | every edge | O(log n) | **hard** — a graph per position *and* letter |
| **C. Wildcard buckets (ours)** | n · L bucket entries | O(L log n + k) | **easy** — filter the function |

B is the instinctive choice and the trap: 26 letters times each position means
either dozens of precomputed graphs or filtering anyway, having already paid
for the edges. With C, locked-letter mode is a filter on the neighbour
function and the search does not change at all:

```ocaml
let locked_neighbors dict ~pos ~letter word =
  Dictionary.neighbors dict word
  |> List.filter (fun w -> w.[pos] = letter)
```

Same `shortest_path`, same `distances`, same difficulty counting — a different
game.

## The lines coverage does not reach

`Search.Bfs` and `Dictionary` are at 100%. In three more modules the one line
left apiece cannot be reached:

- `ladder.ml` — the `invalid_arg` guard on an empty ladder, which
  `check_step`'s own documented precondition forbids reaching.
- `solver.ml` — the `None` branch of the greedy walk in `best_ladder`. A word
  the search put at a positive distance always has a neighbor one step nearer,
  so there is always a next word to take; the branch is there because the type
  says it must be.
- `puzzle.ml` — the matching case in `generate`'s lock preference, where a
  target reachable under the lock is missing from the distances without it.
  Reachable under a lock implies reachable without one, so it never is.

`Api` and `Game` carry the rest of the gap, and it is small. What is left in
`Api` is the error for `/api/solve` finding no ladder, which `Puzzle.custom`
already rules out before it can happen.

Measuring this was worth doing rather than guessing at, twice over. `Ladder`
sat at 56% until the run showed that the gap was not the rules at all but the
`[@@deriving yojson]` functions on `lock` and `step_error`, which are public
in the interface and had no tests; adding the round trips took it to 98.8%.
The same thing then turned up in `Solver`, whose public `stats` record was
converted to JSON and never read back, and in `Puzzle`, where the report
pointed at a `custom` test that worked out the expected difficulty by
repeating the rule it was meant to be checking — so it agreed with itself and
left both of the module's difficulty bands untried. It is now asked of
`Puzzle.custom` itself, over a fixture of eight words that form a single
chain.
