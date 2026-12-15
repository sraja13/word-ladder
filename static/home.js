// The home page: new random games, custom games, and resuming.

// Where errors are shown.
const message = document.getElementById("message");

// Starts a game from [request] and opens the game page.
async function startGame(request) {
  message.textContent = "";
  try {
    // The game page reads the saved game, so save before going there. The
    // request goes with it, for Play again on the win screen.
    saveGame(await post("/api/new", request));
    saveRequest(request);
    location.href = "/game.html";
  } catch (error) {
    message.textContent = error.message;
  }
}

// The slider goes from 0 (easiest) to 1 (hardest). Its thirds are the levels,
// as in Puzzle.difficulty_of_rating.
const slider = document.getElementById("difficulty");
const sliderLabel = document.getElementById("difficulty-label");

function showDifficulty() {
  const rating = Number(slider.value);
  const level =
    rating < 1 / 3 ? "Easy · 3 letters · 3-4 steps"
    : rating < 2 / 3 ? "Medium · 4 letters · 4-6 steps"
    : "Hard · 5 letters · 6-9 steps";
  sliderLabel.textContent = `${rating.toFixed(2)} · ${level}`;
}
slider.addEventListener("input", showDifficulty);
showDifficulty();

// Play makes a random puzzle at the slider's difficulty in the chosen mode.
document.getElementById("new-game").addEventListener("click", () => {
  const mode = document.querySelector("input[name=mode]:checked").value;
  startGame({ difficulty: Number(slider.value), mode });
});

// Custom games use the player's words. The lock is optional.
document.getElementById("custom").addEventListener("submit", (event) => {
  event.preventDefault(); // stop the browser reloading the page
  const request = {
    start: document.getElementById("start").value,
    target: document.getElementById("target").value,
  };
  const lock = document.getElementById("lock").value;
  if (lock !== "") request.lock_position = Number(lock);
  startGame(request);
});

// Resume is only shown when an unfinished game is saved.
const saved = loadGame();
const resume = document.getElementById("resume");
if (saved && saved.status === "in_progress") {
  resume.hidden = false;
  resume.addEventListener("click", () => (location.href = "/game.html"));
}
