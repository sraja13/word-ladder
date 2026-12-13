// Shared by the home and game pages. Loaded before home.js and game.js.

// Where the game is kept in localStorage.
const SAVE_KEY = "word-ladder-game";

// And the /api/new request that started it, so the win and give-up screens
// can offer Play again. The reply says what the puzzle is but not how it was
// asked for: a generated puzzle and a custom one with the same words give the
// same reply, and only the request says which to send again.
const REQUEST_KEY = "word-ladder-request";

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

// Saved once, when the game starts, and not touched by later moves.
function saveRequest(request) {
  localStorage.setItem(REQUEST_KEY, JSON.stringify(request));
}

// The request that started the saved game, or null. A game saved before this
// was added has none, so every caller has to cope without one.
function loadRequest() {
  try {
    return JSON.parse(localStorage.getItem(REQUEST_KEY));
  } catch {
    return null;
  }
}
