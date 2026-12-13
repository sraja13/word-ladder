// The solver page: one POST to /api/solve, and the ladder it answers with.

const message = document.getElementById("message");
const result = document.getElementById("result");

// [word] as letter boxes, with the letter that changed from [previous]
// highlighted. The game page draws its ladder the same way; here the words sit
// in a row rather than a column, so the arrows between them do the work the
// line breaks do there.
function wordElement(word, previous, lockPosition) {
  const element = document.createElement("span");
  element.className = "word";
  [...word].forEach((letter, i) => {
    const cell = document.createElement("span");
    cell.textContent = letter;
    // The server counts lock positions from 1, as the player does.
    if (lockPosition && i === lockPosition - 1) cell.classList.add("locked");
    // The start word has nothing before it, so nothing is highlighted.
    if (previous && previous[i] !== letter) cell.classList.add("changed");
    element.appendChild(cell);
  });
  return element;
}

// Shows [reply]: "7 steps:" and the ladder, wrapping on narrow screens.
function showLadder(reply, lockPosition) {
  const heading = document.createElement("p");
  heading.className = "steps";
  // A one-word answer is possible: solving a word to itself takes no steps.
  heading.textContent =
    reply.steps === 1 ? "1 step:" : `${reply.steps} steps:`;

  const ladder = document.createElement("div");
  ladder.className = "solution";
  reply.ladder.forEach((word, i) => {
    // An arrow before every word but the first. It is its own element so a
    // line can break after it rather than inside a word.
    if (i > 0) {
      const arrow = document.createElement("span");
      arrow.className = "arrow";
      arrow.textContent = "→";
      ladder.appendChild(arrow);
    }
    ladder.appendChild(wordElement(word, reply.ladder[i - 1], lockPosition));
  });

  result.replaceChildren(heading, ladder);
  result.hidden = false;
}

document.getElementById("solve").addEventListener("submit", async (event) => {
  event.preventDefault(); // stop the browser reloading the page
  message.textContent = "";
  result.hidden = true;

  const request = {
    start: document.getElementById("start").value,
    target: document.getElementById("target").value,
  };
  const lock = document.getElementById("lock").value;
  if (lock !== "") request.lock_position = Number(lock);

  try {
    showLadder(await post("/api/solve", request), request.lock_position);
  } catch (error) {
    // Every reason a pair can't be solved arrives as a message to show: not a
    // word, different lengths, the lock, or no ladder at all.
    message.textContent = error.message;
  }
});
