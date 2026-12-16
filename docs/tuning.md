# Tuning the generator

Measurements behind the generator, kept out of the [Readme](../Readme.md).
Timings are from one laptop and are meant as proportions, not promises.

## Dec 13

The weights and the generator were tuned against 100 generations for each
level and mode, counting the puzzles whose best ladder left the common list
and timing every one:

| | odd ladders | median | slowest |
|---|---|---|---|
| Easy, Medium, Hard classic; Easy, Medium locked | 0 / 100 | 3-87 ms | 177 ms |
| Hard locked | 27 / 100 | 91 ms | 359 ms |

Before that, Hard locked took **542 ms** at the median and 790 ms at worst,
and 43% of its ladders used a word the player would not know. Three things
did it, and only the first is about the weights:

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

## Raising the common list

Hard locked still used an odd word in 27 of 100 tries after that, and no
amount of searching harder would fix it: for many locked pairs there is no
all-common ladder to find. Their ladders are six to nine steps, every word of
which has to be common, and the lock has already removed most of the
alternative routes.

Raising the common list from 3,000 to 5,000 words fixed it. The same
measurement afterwards:

| | odd ladders | median | slowest |
|---|---|---|---|
| Easy, Medium, Hard classic; Easy, Medium locked | 0 / 100 | 4-95 ms | 177 ms |
| Hard locked | 0 / 100 | 102 ms | 581 ms |

Every level and mode is now at 0 of 100, with no generation failures. What is
left is the time: Hard locked's slowest of 100 is over the design doc's
200 ms budget, because the generator now asks for an all-common ladder many
more times before settling for less.
