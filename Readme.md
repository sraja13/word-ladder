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

`Dream`, the web server library, needs two system libraries that opam cannot
install for you. On macOS:

```sh
brew install gmp libev        # system libraries, not opam packages
```

On Debian or Ubuntu they are `libgmp-dev` and `libev-dev`. Everything else
comes from opam:

```sh
opam install . --deps-only --with-test   # install dependencies
dune build                   # build the library
dune test                    # run every test suite
dune exec bin/server.exe     # the game server, at http://localhost:8080
dune exec bin/solve.exe -- cold warm   # the command line solver
dune exec example/maze/maze.exe   # the search library on a non-word graph
```

Then open <http://localhost:8080> to play.

### Coverage

Both libraries are instrumented with `bisect_ppx_ng`. The measurement files
have to be written outside dune's sandbox, or they are discarded with it, so
`BISECT_FILE` must be set to an absolute path:

```sh
COV=$(mktemp -d)
dune build --instrument-with bisect_ppx_ng @all
(cd _build/default/test &&
   for t in test_bfs test_ladder test_puzzle test_dictionary test_game \
            test_solver test_api; do
     BISECT_FILE=$COV/$t ./$t.exe > /dev/null
   done)
bisect-ppx-report summary --coverage-path $COV --per-file
bisect-ppx-report html    --coverage-path $COV   # _coverage/index.html
```

```
100.00 %    75/75     src/search/bfs.ml
100.00 %    59/59     src/dictionary.ml
 99.45 %   181/182    src/puzzle.ml
 98.99 %    98/99     src/solver.ml
 98.81 %    83/84     src/ladder.ml
 97.83 %   135/138    src/api.ml
 93.65 %    59/63     src/game.ml
 98.57 %   690/700    Project coverage
```

Every module is now above the Dec 16 target of 90%. `Search.Bfs` and
`Dictionary` are complete, and in three more the one line left apiece is one
that cannot be reached:

- `ladder.ml` — the `invalid_arg` guard on an empty ladder, which
  `check_step`'s own documented precondition forbids reaching.
- `solver.ml` — the `None` branch of the greedy walk in `best_ladder`. A word
  the search put at a positive distance always has a neighbor one step nearer,
  so there is always a next word to take; the branch is there because the type
  says it must be.
- `puzzle.ml` — the matching case in `generate`'s lock preference, where a
  target reachable under the lock is missing from the distances without it.
  Reachable under a lock implies reachable without one, so it never is.

`Api` and `Game` carry the rest of the gap, and it is small: the tests cover
hints and giving up on a game in progress (including when the target can't be
reached), new random and custom games, locks, and solving. What is left in
`Api` is the error for `/api/solve` finding no ladder, which `Puzzle.custom`
already rules out before it can happen.

Measuring this is worth doing rather than guessing at, twice over. `Ladder`
sat at 56% until the run showed that the gap was not the rules at all but the
`[@@deriving yojson]` functions on `lock` and `step_error`, which are public
in the interface and had no tests; adding the round trips took it to 98.81%.
The same thing then turned up in `Solver`, whose public `stats` record was
converted to JSON and never read back, and in `Puzzle`, where the report
pointed at a `custom` test that worked out the expected difficulty by
repeating the rule it was meant to be checking — so it agreed with itself and
left both of the module's difficulty bands untried. It is now asked of
`Puzzle.custom` itself, over a fixture of eight words that form a single
chain.

The Dream demos in `demo/` are the ones written to prove the library worked
on both laptops before the server was built. They need the same `gmp` and
`libev` as the server:

```sh
dune exec demo/dream/demo.exe     # then open http://localhost:8080
```

## What works

| Module | State | Tests |
|---|---|---|
| [`Search.Bfs`](src/search/bfs.mli) | **Complete.** `shortest_path`, `distances`, all four semirings, `Paths.summarize` | 56 |
| [`Ladder`](src/ladder.mli) | **Complete.** The step rules, whole-ladder validation, error messages, JSON | 50 |
| [`Solver`](src/solver.mli) | **Complete.** `shortest_ladder`, `distance`, `distances_from`, `stats_from`, `best_ladder`, `forgiveness` | 50, 7 of them QCheck |
| [`Puzzle`](src/puzzle.mli) | **Complete.** The difficulty tables, `hardness`, `generate` for both modes, `custom` | 44 |
| [`Dictionary`](src/dictionary.mli) | **Complete.** Word set, wildcard-bucket index, `neighbors`, familiarity weights | 11, 1 of them QCheck |
| [`Game`](src/game.mli) | **Complete.** Every action, scoring, JSON | 29 |
| [`Api`](src/api.mli) and [`bin/server.ml`](bin/server.ml) | **Complete.** Every route, request checking and error messages | 28 |
| [`bin/solve.ml`](bin/solve.ml) | **Complete.** The command line solver from section 2.5, with the same output as the design doc | checked by hand |
| Front end ([`static/`](static/)) | Home, game and solver pages: guessing, hints, undo, give up, locked letter display, the win and give-up screens, saving to `localStorage` | checked in a browser |

**270 tests, all passing.** Every commit in the history builds and passes its
own tests on its own.

**The game is playable end to end.** `dune exec bin/server.exe` serves the
home and game pages, and the routes that each half of the project was
waiting on the other for now answer: `/api/new` generates at any difficulty
in either mode, `/api/hint` walks the best ladder a word at a time,
`/api/give-up` reveals a solution `Ladder.is_valid` accepts, `/api/solve`
answers the design doc's `black` to `white` in its seven steps, and the
score charges for the hints. Every endpoint in section 2.6 was checked with
`curl`, the error cases included.

Every page has been played through in a browser, most recently a Hard locked
puzzle solved by hints alone: `shiny → shine → shire → share → shark → shack
→ shock`, the locked `h` boxed in every word and the score bottoming out at
the minimum 10 for using six of them. The solver page answers the design
doc's own example, `black` to `white` in seven steps, and says so plainly
when two words cannot be joined.

## Not working yet

Everything in sections 2.1 to 2.6 of the design doc is built. What is left is
one known rough edge.

- **Hard locked puzzles are the slowest to make.** Their median is about
  100 ms, but the slowest of 100 took 581 ms, over the design doc's 200 ms
  budget. The lock thins out the graph, so the generator sometimes tries many
  start words before one has an all-common ladder.

Hard locked puzzles used to use an odd word in 27 of 100 tries. Raising the
common list from 3,000 to 5,000 words (see Data, below) fixed that: every
level and mode is now at 0 of 100.

### Tuning, Dec 13

The weights and the generator were tuned against 100 generations for each
level and mode, counting the puzzles whose best ladder left the common list
and timing every one:

| | odd ladders | median | slowest |
|---|---|---|---|
| Easy, Medium, Hard classic; Easy, Medium locked | 0 / 100 | 3-87 ms | 177 ms |
| Hard locked | 27 / 100 | 91 ms | 359 ms |

After raising the common list to 5,000 words, the same measurement gave:

| | odd ladders | median | slowest |
|---|---|---|---|
| Easy, Medium, Hard classic; Easy, Medium locked | 0 / 100 | 4-95 ms | 177 ms |
| Hard locked | 0 / 100 | 102 ms | 581 ms |

Before, Hard locked took **542 ms** at the median and 790 ms at worst, and
43% of its ladders used an odd word. Three things did it, and only the first
is about the weights:

**The rating's four weights moved to 0.3 / 0.3 / 0.1 / 0.3.** Rarity came
down because it is nearly always zero where it is read: a candidate only
survives the first familiarity pass if its best ladder is all common words,
which is a rarity of exactly 0. Weighting it as though it told puzzles apart
only flattened the three measures that do. A Hard puzzle now reaches above
the bottom of its band more often than it used to.

**The step count is chosen, not left to chance.** The three forgiveness
searches now go to candidates whose length is near what the level aims at,
with a step of slack. Before, the step count was whatever the filters left
most of — and that is the bottom of the band, because a short ladder is
likelier to be made of common words than a long one. Sorting strictly by the
aim turned out to be worse than not sorting at all: it pinned every Easy
puzzle to 3 steps and every Medium one to 5. The slack is what keeps the
variety.

**The expensive search is skipped on starts that cannot win.** This is where
the 542 ms went. Locked mode runs two searches per start: a locked one, under
2 ms on a graph the lock has thinned, and an unlocked one costing twenty,
used only to check that the lock makes the puzzle harder. The second was
being run on every start, including the great majority that had already
failed the familiarity floor and could not have produced a puzzle whatever it
said. Checking the floor first leaves those starts at 2 ms instead of 22, and
it is what pays for asking the floor far more times before settling.

Timings are from one laptop and are meant as proportions, not promises.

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
3,871 string comparisons against every four-letter word.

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

`data/` holds 13,405 words — 963 of three letters, 3,862 of four and 8,580 of
five — plus usage counts and a 5,000-word common list used for puzzle start
and target words. The common list is the 5,000 most used words, and those are
also the words with familiarity 1.0. It was 3,000 words, but that was too few
for Hard locked puzzles to find ladders made only of common words. `data/generate.sh` regenerates them.

Two hand-written lists keep odd words out of the game:

- `offensive.rot13`: slurs and sexual words, stored in ROT13 so they aren't
  readable at a glance (`tr 'a-z' 'n-za-m' < data/offensive.rot13` decodes
  it). They are removed from every list, so they are never puzzles, hints or
  solutions, and can't be guessed.
- `uncommon.txt`: names and abbreviations that are only common online, like
  `hong`, `mib` and `texas`. They can still be guessed, but they never count
  as common, so puzzles and hints avoid them.

## AI use

We used AI assistance (Claude) for parts of the project:

- Planning and writing the semiring-based path summaries in `Search.Bfs`:
  the `SEMIRING` signature, the `Count`, `Sum_product`, `Max_product` and
  `Product` instances, and the `Paths` functor that summarises every shortest
  path in one search. We also used it to work out which laws the semirings
  had to satisfy, and why, before writing the tests that check them.
- Puzzle generation in `Puzzle.generate`: the hardness rating and its
  weights, the familiarity passes, the common-word preference, and choosing
  candidates by step count
- `Api`, `bin/server.ml` and `bin/solve.ml`
- The front end in `static/`
- The word filters (`data/offensive.rot13`, `data/uncommon.txt`)
- Some of the tests, including the guess, hint, give up and new game tests in
  `test/test_game.ml` and `test/test_api.ml`

We reviewed and tested all of this code and can explain how it works.
