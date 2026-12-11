// Shared by the home and game pages. Loaded before home.js and game.js.

// Where the game is kept in localStorage.
const SAVE_KEY = "word-ladder-game";

// Sends [body] to the server. Returns its reply, or throws its error message.
async function post(path, body) {
  const response = await fetch(path, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(body),
  });
  // Crashes give a plain-text page instead of JSON.
  let reply;
  try {
    reply = await response.json();
  } catch {
    throw new Error("Something went wrong on the server.");
  }
  // Our errors come back as { "error": message } with status 400 or 404.
  if (!response.ok) throw new Error(reply.error || "Something went wrong.");
  return reply;
}

// The game is saved after every move, so reloading keeps your place.
function saveGame(reply) {
  localStorage.setItem(SAVE_KEY, JSON.stringify(reply));
}

// The saved game, or null if there isn't a readable one.
function loadGame() {
  try {
    return JSON.parse(localStorage.getItem(SAVE_KEY));
  } catch {
    return null;
  }
}
