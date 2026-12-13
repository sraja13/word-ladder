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

// Easy, Medium and Hard make a random puzzle in the chosen mode.
for (const button of document.querySelectorAll("[data-difficulty]")) {
  button.addEventListener("click", () => {
    const mode = document.querySelector("input[name=mode]:checked").value;
    startGame({ difficulty: button.dataset.difficulty, mode });
  });
}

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
