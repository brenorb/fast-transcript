export const title = "Open the last meeting with speech";
export const state = v => v.phase;
const labels = {
  "Open": "newest has speech",
  "Silent": "newest transcript is blank",
  "Skip": "newest is interrupted or unreadable",
  "Continue": "skip empty transcript",
  "Wrong": "open the blank transcript",
  "Older": "find a readable meeting",
  "NoneLeft": "reach the end of history",
  "Done": "finish"
};
export const step = action => labels[action];
