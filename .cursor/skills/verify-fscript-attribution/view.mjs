export const title = "Avoid assigning overlapping voices";
export const state = v => v.phase;
const labels = {
  "Single": "one speaker is active",
  "Quiet": "no speaker is active",
  "Two": "two speakers overlap",
  "Unknown": "leave the interval unlabeled",
  "Guess": "pick the first voice",
  "Done": "finish"
};
export const step = action => labels[action];
