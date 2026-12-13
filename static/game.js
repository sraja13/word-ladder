// The game page: shows the ladder and sends each move to the server.

// The latest reply from the server. It holds the game and what to show.
let state = loadGame();

// Errors and hints are shown here.
const message = document.getElementById("message");
const guessInput = document.getElementById("guess");

// 1 -> "1st", 2 -> "2nd", and so on. Words are at most 5 letters.
function ordinal(n) {
  return n + (["th", "st", "nd", "rd"][n] || "th");
}

// [word] as letter boxes. The locked letter is boxed, and the letter that
// changed from [previous] is highlighted.
function wordElement(word, previous) {
  const element = document.createElement("span");
  element.className = "word";
  [...word].forEach((letter, i) => {
    const cell = document.createElement("span");
    cell.textContent = letter;
    // The server counts lock positions from 1.
    if (state.lock && i === state.lock.position - 1) cell.classList.add("locked");
    // The start word has no previous word, so nothing is highlighted.
    if (previous && previous[i] !== letter) cell.classList.add("changed");
    element.appendChild(cell);
  });
  return element;
}

// Adds a paragraph with [text] to [parent].
function addLine(parent, text) {
  const line = document.createElement("p");
  line.textContent = text;
  parent.appendChild(line);
}

// A labelled ladder, as a row of letter boxes with arrows between them: the
// same drawing the solver page uses, so a revealed solution reads like one.
// The player's own ladder is compared word to word, which is what highlights
// the letter each step changed.
function addLadder(parent, label, words) {
  const line = document.createElement("p");
  line.className = "ladder-label";
  line.textContent = label;
  parent.appendChild(line);

  const row = document.createElement("div");
  row.className = "solution";
  words.forEach((word, i) => {
    if (i > 0) {
      const arrow = document.createElement("span");
      arrow.className = "arrow";
      arrow.textContent = "→";
      row.appendChild(arrow);
    }
    row.appendChild(wordElement(word, words[i - 1]));
  });
  parent.appendChild(row);
}

// A row of buttons closing the summary: Play again, which repeats the request
// that started this game, and Home. A game saved before requests were kept has
// none, and then Home is the only way on.
function addEndButtons(parent) {
  const row = document.createElement("div");
  row.className = "row";

  const request = loadRequest();
  if (request) {
    const again = document.createElement("button");
    again.textContent = "Play again";
    again.addEventListener("click", async () => {
      again.disabled = true; // one puzzle per click, however slow it is
      message.textContent = "";
      message.className = "";
      try {
        // Straight back into a new game: same difficulty and mode, or the same
        // words again for a custom puzzle.
        state = await post("/api/new", request);
        saveGame(state);
        render();
      } catch (error) {
        message.textContent = error.message;
        message.className = "error";
        again.disabled = false;
      }
    });
    row.appendChild(again);
  }

  const home = document.createElement("a");
  home.className = "button";
  home.href = "/";
  home.textContent = "Home";
  row.appendChild(home);

  parent.appendChild(row);
}

// The win or give-up summary.
function showResult() {
  const result = document.getElementById("result");
  result.replaceChildren(); // clear any old summary
  const heading = document.createElement("h2");
  result.appendChild(heading);
  if (state.status === "won") {
    heading.textContent = "You solved it!";
    addLadder(result, "Your ladder:", state.ladder);

    // Steps against the best possible, which is what the score is measured
    // from: a 4-step win on a 4-step puzzle is worth the same as a 9-step win
    // on a 9-step one.
    const stats = document.createElement("p");
    stats.className = "stats";
    [
      [`${state.ladder.length - 1}`, "Your steps"],
      [`${state.optimal_steps}`, "Best possible"],
      [`${state.hints_used}`, state.hints_used === 1 ? "Hint" : "Hints"],
    ].forEach(([value, label]) => {
      const item = document.createElement("span");
      const number = document.createElement("strong");
      number.textContent = value;
      item.appendChild(number);
      item.appendChild(document.createTextNode(` ${label}`));
      stats.appendChild(item);
    });
    result.appendChild(stats);

    const score = document.createElement("p");
    score.className = "score";
    score.textContent = `Score: ${state.score} / 100`;
    result.appendChild(score);
  } else {
    // Gave up. The solution is empty if the words aren't connected, which a
    // custom puzzle can only be when the lock is what separates them.
    heading.textContent = "Here's a solution";
    addLadder(result, "Your ladder:", state.ladder);
    const solution = state.solution || [];
    if (solution.length > 0) addLadder(result, "A best ladder:", solution);
    else addLine(result, "No ladder connects these words.");
  }
  addEndButtons(result);
}

// Redraws the whole page from [state].
function render() {
  document.getElementById("title").textContent =
    `${state.start.toUpperCase()} → ${state.target.toUpperCase()}`;
  document.getElementById("info").textContent =
    `${state.difficulty} · best: ${state.optimal_steps} steps`;

  // The lock line only shows in locked letter mode.
  const lock = document.getElementById("lock");
  lock.hidden = !state.lock;
  if (state.lock) {
    lock.textContent =
      `Locked: ${ordinal(state.lock.position)} letter = ` +
      state.lock.letter.toUpperCase();
  }

  // One line per word. Each is compared to the word before it.
  const ladder = document.getElementById("ladder");
  ladder.replaceChildren();
  state.ladder.forEach((word, i) => {
    const item = document.createElement("li");
    item.appendChild(wordElement(word, state.ladder[i - 1]));
    ladder.appendChild(item);
  });

  document.getElementById("counts").textContent =
    `Steps: ${state.ladder.length - 1}   Hints: ${state.hints_used}`;

  // When the game ends, swap the controls for the summary.
  const over = state.status !== "in_progress";
  document.getElementById("play").hidden = over;
  document.getElementById("result").hidden = !over;
  if (over) showResult();
  else guessInput.focus();
}

// Sends an action with the current game, then saves and shows the reply.
// Returns whether it worked.
async function act(path, extra = {}) {
  message.textContent = "";
  message.className = "";
  try {
    // The server doesn't store games, so we send ours each time.
    state = await post(path, { game: state.game, ...extra });
    saveGame(state);
    render();
    return true;
  } catch (error) {
    message.textContent = error.message;
    message.className = "error";
    return false;
  }
}

// Submit a guess. On success the box is cleared; on an error the word stays
// so it can be fixed.
document.getElementById("guess-form").addEventListener("submit", async (event) => {
  event.preventDefault(); // stop the browser reloading the page
  const word = guessInput.value.trim();
  if (word === "") return;
  if (await act("/api/guess", { word })) guessInput.value = "";
});

// A hint adds the next word of a best ladder and says which word it was.
document.getElementById("hint").addEventListener("click", async () => {
  if (await act("/api/hint")) message.textContent = `Hint: ${state.hint}`;
});

// Undo removes the last word. Give up shows a solution and ends the game.
document.getElementById("undo").addEventListener("click", () => act("/api/undo"));
document.getElementById("give-up").addEventListener("click", () => act("/api/give-up"));

// With nothing saved, there's no game to show.
if (state) render();
else location.replace("/");
