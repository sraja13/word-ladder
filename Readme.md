# Word ladder

Turn `cold` into `warm`, changing one letter at a time, every step a real
word:

```
cold -> cord -> card -> ward -> warm
```

The game generates puzzles at any difficulty from 0 to 1, chosen with a
slider, gives hints, and scores you against the shortest possible solution.
A locked-letter mode freezes one position for the whole ladder.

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

## The two ideas

**The search is a general library.** `Search.Bfs` in
[`src/search/`](src/search/) is a separate dune library with no dependencies
at all, so it cannot see `Dictionary` and cannot know what a word is. A graph
is not a data structure here, it is a function:

```ocaml
type neighbors = Node.t -> Node.t list
```

Nothing is ever built. That is what makes locked-letter mode a filter on the
neighbour function rather than a change to the search, and it is why the same
library solves a grid maze in [`example/maze/`](example/maze/maze.ml) without
a line of it changing. A `Paths` functor over a **semiring** then summarises
every shortest path in one pass — counting them, or weighting them by how
familiar their words are — which is where a puzzle's difficulty comes from.

**Neighbours come from wildcard buckets.** Comparing a word against every
other word is O(n) per lookup, and the search does one lookup per word it
reaches. Instead each word of length L is filed under L patterns, one per
position, with that letter taken out — a record of the part before the gap
and the part after, so `cold` goes under `("", "old")`, `("c", "ld")`,
`("co", "d")` and `("col", "")`. Its neighbours are the union of its own four
buckets, minus itself: **15 neighbours from 4 map lookups**, instead of 3,862
string comparisons against every four-letter word.

Both are written up properly in
[`docs/design-notes.md`](docs/design-notes.md), including why no word can
appear in two of its own buckets, which is what lets the union skip
deduplication.

## What works

| Module | State | Tests |
|---|---|---|
| [`Search.Bfs`](src/search/bfs.mli) | **Complete.** `shortest_path`, `distances`, all four semirings, `Paths.summarize` | 56 |
| [`Ladder`](src/ladder.mli) | **Complete.** The step rules, whole-ladder validation, error messages, JSON | 50 |
| [`Solver`](src/solver.mli) | **Complete.** `shortest_ladder`, `distance`, `distances_from`, `stats_from`, `best_ladder`, `forgiveness` | 50, 7 of them QCheck |
| [`Puzzle`](src/puzzle.mli) | **Complete.** The difficulty slider and tables, `hardness`, `generate` for both modes, `custom` | 50 |
| [`Dictionary`](src/dictionary.mli) | **Complete.** Word set, pattern-bucket index, `neighbors`, familiarity weights | 12, 1 of them QCheck |
| [`Game`](src/game.mli) | **Complete.** Every action, scoring, JSON | 29 |
| [`Api`](src/api.mli) and [`bin/server.ml`](bin/server.ml) | **Complete.** Every route, request checking and error messages | 28 |
| [`bin/solve.ml`](bin/solve.ml) | **Complete.** The command line solver, with the same output as the design doc | checked by hand |
| Front end ([`static/`](static/)) | Home, game and solver pages: guessing, hints, undo, give up, locked letter display, the win and give-up screens, saving to `localStorage` | checked in a browser |

**275 tests, all passing.** Every endpoint in section 2.6 of the design doc
was checked with `curl`, the error cases included, and every page has been
played through in a browser.

The one rough edge left: **Hard locked puzzles are the slowest to make.**
Their median is about 100 ms, but the slowest of 100 took 581 ms, over the
design doc's 200 ms budget. The lock thins out the graph, so the generator
sometimes tries many start words before one has an all-common ladder. The
measurements behind that, and the tuning that got Hard locked down from
542 ms, are in [`docs/tuning.md`](docs/tuning.md).

## Tests and coverage

Both libraries are instrumented with `bisect_ppx_ng`, and `test/dune` is set
up the way the course assignments are, so coverage is:

```sh
dune test --instrument-with bisect_ppx_ng
bisect-ppx-report summary --per-file
bisect-ppx-report html       # _coverage/index.html
```

```
100.00 %    75/75     src/search/bfs.ml
100.00 %    61/61     src/dictionary.ml
 99.47 %   189/190    src/puzzle.ml
 98.99 %    98/99     src/solver.ml
 98.80 %    82/83     src/ladder.ml
 97.81 %   134/137    src/api.ml
 93.22 %    55/59     src/game.ml
 98.58 %   694/704    Project coverage
```

Every module is above the 90% target. The handful of lines left are either
unreachable by construction or error paths another module already rules out;
they are listed in [`docs/design-notes.md`](docs/design-notes.md).

## Scoring

The score is measured against the best possible solution for that puzzle, so a
3-step Easy puzzle and a 9-step Hard one both start at 100:

```
score = 0                                               if not won
      = max 10 (100 - 10 x extra steps - 15 x hints)    if won
```

`extra steps` is your steps minus `Puzzle.optimal_steps`, the BFS distance
computed when the puzzle was generated (under the lock, in locked-letter
mode). A hint costs more than a wasted step on purpose: wandering should be
cheaper than being told the answer.

## Data

`data/` holds 13,405 words — 963 of three letters, 3,862 of four and 8,580 of
five — plus usage counts and a 5,000-word common list used for puzzle start
and target words. The common list is the 5,000 most used words, and those are
also the words with familiarity 1.0. It was 3,000, but that was too few for
Hard locked puzzles to find ladders made only of common words.
`data/generate.sh` regenerates them.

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
- Most of the test suite, including the guess, hint, give up and new game
  tests in `test/test_game.ml` and `test/test_api.ml`, the semiring law
  checks in `test/test_bfs.ml`, and the QCheck properties in
  `test/test_solver.ml`

To be plain about the scale rather than just the list: this was substantial
help across most of the project, not an occasional assist. The commit
messages in the git log describe that work in detail and are a fair record of
it. What stayed ours is the design in `Design.md`, how we decided to build it
and the order we went about it in, reviewing and testing every change, and
the measurements behind the tuning.

We reviewed and tested all of this code and can explain how it works.

## Further reading

- [`Design.md`](Design.md) — the design document the project was built from
- [`docs/design-notes.md`](docs/design-notes.md) — how each thing is
  represented, the representations we chose against, and the bucket index in
  full
- [`docs/tuning.md`](docs/tuning.md) — the generator measurements
