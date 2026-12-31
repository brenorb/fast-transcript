export const title = "Keep dictation separate from a meeting";
export const state = v => v.phase;
const labels = {
  "Begin": "start a meeting before callback",
  "Finish": "clip arrives while idle",
  "Ignore": "discard late clip",
  "Overlap": "deliver late clip",
  "Done": "finish"
};
export const step = action => labels[action];
