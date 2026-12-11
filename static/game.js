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

// The win or give-up summary.
function showResult() {
  const result = document.getElementById("result");
  result.replaceChildren(); // clear any old summary
  const heading = document.createElement("h2");
  result.appendChild(heading);
  if (state.status === "won") {
    heading.textContent = "You solved it!";
    addLine(result, state.ladder.join(" → "));
    addLine(
      result,
      `Your steps: ${state.ladder.length - 1}   ` +
        `Best possible: ${state.optimal_steps}   Hints: ${state.hints_used}`,
    );
    addLine(result, `Score: ${state.score} / 100`);
  } else {
    // Gave up. The solution is empty if the words aren't connected.
    heading.textContent = "Here's a solution";
    addLine(result, `Your ladder: ${state.ladder.join(" → ")}`);
    const solution = state.solution || [];
    addLine(
      result,
      solution.length > 0
        ? `A best ladder: ${solution.join(" → ")}`
        : "No ladder connects these words.",
    );
  }
  const home = document.createElement("a");
  home.className = "button";
  home.href = "/";
  home.textContent = "New game";
  result.appendChild(home);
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
