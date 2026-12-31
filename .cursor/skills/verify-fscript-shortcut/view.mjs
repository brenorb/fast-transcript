export const title = "Filter repeated shortcut events";
export const state = v => v.phase;
const labels = {
  "Down": "press shortcut",
  "Repeat": "receive a repeated press",
  "Filter": "ignore repeated edge",
  "Duplicate": "enqueue duplicate edge",
  "Up": "release the shortcut",
  "Done": "finish"
};
export const step = action => labels[action];
