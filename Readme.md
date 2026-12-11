# Word ladder

Turn `cold` into `warm`, changing one letter at a time, every step a real
word:

```
cold -> cord -> card -> ward -> warm
```

The game generates puzzles at three difficulties, gives hints, and scores you
against the shortest possible solution. A locked-letter mode freezes one
position for the whole ladder.

Built for OCaml 5.5.0 with dune 3.24.

## Building and running

```sh
opam install . --deps-only --with-test   # install dependencies
dune build                   # build the library
dune test                    # run every test suite
dune exec example/maze/maze.exe   # the search library on a non-word graph
dune exec bin/server.exe     # the game server, at http://localhost:8080
```

### Coverage

Both libraries are instrumented with `bisect_ppx_ng`. The measurement files
have to be written outside dune's sandbox, or they are discarded with it, so
`BISECT_FILE` must be set to an absolute path:

```sh
COV=$(mktemp -d)
dune build --instrument-with bisect_ppx_ng @all
(cd _build/default/test &&
   for t in test_bfs test_ladder test_puzzle test_dictionary test_game \
            test_api; do
     BISECT_FILE=$COV/$t ./$t.exe > /dev/null
   done)
bisect-ppx-report summary --coverage-path $COV --per-file
bisect-ppx-report html    --coverage-path $COV   # _coverage/index.html
```

```
100.00 %    75/75     src/search/bfs.ml
 98.81 %    83/84     src/ladder.ml
 96.61 %    57/59     src/dictionary.ml
 84.85 %    28/33     src/puzzle.ml
 80.43 %   111/138    src/api.ml
 77.78 %    49/63     src/game.ml
  0.00 %     0/20     src/solver.ml
 85.38 %   403/472    Project coverage
```

The uncovered lines are the stubs listed under "Not working yet": the
`failwith` bodies in `Puzzle` and `Solver`, and the parts of `Game` that call
them. `Search.Bfs` is fully covered and `Ladder` is complete but for one
unreachable branch of its derived JSON reader.

Measuring this is worth doing rather than guessing at: `Ladder` sat at 56%
until the run showed that the gap was not the rules at all but the
`[@@deriving yojson]` functions on `lock` and `step_error`, which are public
in the interface and had no tests. Adding the round trips took it to 98.81%.
The project figure is held down by `Solver`, which is 20 unreached stub lines
until its search code is written; the modules that are finished are all above
96%.

The Dream web demos need two system libraries first:

```sh
brew install gmp libev
opam install dream lwt_ppx
dune exec demo/dream/demo.exe     # then open http://localhost:8080
```

## What works

| Module | State | Tests |
|---|---|---|
| [`Search.Bfs`](src/search/bfs.mli) | **Complete.** `shortest_path`, `distances`, all four semirings, `Paths.summarize` | 56 |
| [`Ladder`](src/ladder.mli) | **Complete.** The step rules, whole-ladder validation, error messages, JSON | 50 |
| [`Puzzle`](src/puzzle.mli) | Types, `word_length`, `step_range`, JSON conversion | 11 |
| [`Dictionary`](src/dictionary.mli) | Word set, wildcard-bucket index, `neighbors` | 11 |
| [`Game`](src/game.mli) | **Complete**, but `hint` and `give_up` wait on the `Solver` stubs | 24 |
| [`Api`](src/api.mli) and [`bin/server.ml`](bin/server.ml) | **Complete.** Every route, request checking and error messages. Routes that generate or solve puzzles wait on the stubs | 19 |
| Front end ([`static/`](static/)) | Home page and game page: guessing, undo, locked letter display, win screen, saving to `localStorage`. New game, hint and give up wait on the stubs | checked in a browser |

**171 tests, all passing.** Every commit in the history builds and passes its
own tests on its own.

## Not working yet

- All of `Solver` (stubs in `src/solver.ml` so `Game` builds), and
  `Puzzle.hardness` / `generate` / `custom`, are stubs that raise. They are no
  longer blocked — `Dictionary` landed — they are simply not written yet.
- The solver page. The win and give-up screens are basic versions on the
  game page.
- Difficulty tuning, forgiveness, and locked-letter generation.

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

[`example/maze/maze.ml`](example/maze/maze.ml) solves a 4x4 grid maze with the
same library. Nodes are `(row, column)` pairs and the walls live in the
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

## Module design: how each thing is represented

| Thing | Representation | Abstract? |
|---|---|---|
| A word | `string`, lowercase a-z, enforced at `Dictionary.of_words` | - |
| A ladder | `string list`, start word first | no |
| The dictionary | `Dictionary.t`: word set, wildcard buckets, frequency counts | **yes** |
| The graph | nothing - a `string -> string list` function | - |
| The lock | `{ position : int; letter : char }`; `lock option`, `None` = classic | no |
| A rule violation | `step_error` variant carrying the offending words | no |
| A puzzle | `Puzzle.t` record: start, target, difficulty, optimal_steps, lock | no |
| Difficulty measures | `Solver.stats` record of four numbers | no |
| A game | `Game.t`, immutable; every action returns a new one | **yes** |
| Game outcome | `In_progress \| Won \| Gave_up of string list` | no |

Four decisions run through that table.

**Abstract exactly where the internals should stay free to change.**
`Dictionary.t` hides the wildcard index because that index is an
implementation detail: neighbour caching could be added later without the
interface moving. `Game.t` is abstract so a player cannot hand-build a ladder
into existence. Everything else is a plain record, because for a puzzle or a
stats block the fields *are* the meaning, and hiding them would only force us
to write six accessors.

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
every guess, and a QCheck test asserts that every ladder the solver returns is
valid.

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

## The dictionary index: how the bucket union works

A word's neighbours are the dictionary words differing from it in exactly one
position. The obvious way is to compare against every word, which is O(n) per
lookup — and the BFS does one lookup per word it reaches, so that cost lands
in the inner loop of everything.

Instead, each word of length L is filed under **L wildcard patterns**, one per
position, with that position blanked out. `cold` goes under four keys:

```
_old    c_ld    co_d    col_
```

The index is an immutable `Map` from pattern to word list. Building it is one
pass over the word list, O(n · L log n).

To find the neighbours of `cold`, look up its four own patterns and take the
union. From `data/words.txt`:

| Pattern | Bucket |
|---|---|
| `_old` | bold **cold** fold gold hold mold sold told wold |
| `c_ld` | **cold** |
| `co_d` | coed **cold** cord |
| `col_` | cola **cold** cole cols colt coly |

Union, minus `cold` itself: **15 neighbours from 4 map lookups**, instead of
3,903 string comparisons against every four-letter word.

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

**Lengths can never collide.** A pattern is as long as the word it came from,
so `col_` and `cold_` are different keys. Words of different lengths are never
neighbours, which is exactly the rule a ladder needs.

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

## Scoring

The score is measured against the best possible solution for that puzzle, so a
3-step Easy puzzle and a 9-step Hard one both start at 100:

```
score = 0                                               if not won
      = max 10 (100 - 10 x extra steps - 15 x hints)    if won
```

`extra steps` is your steps minus `Puzzle.optimal_steps`, which is the BFS
distance computed when the puzzle was generated (under the lock, in
locked-letter mode). A hint costs more than a wasted step on purpose:
wandering should be cheaper than being told the answer.

## Data

`data/` holds 13,511 words — 972 of three letters, 3,903 of four and 8,636 of
five — plus usage counts and a 3,000-word common list used for puzzle start
and target words. `data/generate.sh` regenerates them.

## How we handled the advisor's comments

TODO: this section still needs writing, and needs the advisor's actual
comments on the proposal to write it against. It is part of the 24% for
module design.
