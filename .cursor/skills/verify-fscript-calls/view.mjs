export const title = "Confirm a call before offering it";
export const state = v => v.phase;
const labels = {
  "Detect": "observe input and output",
  "Gap": "lose continuity",
  "Short": "sample before confirmation",
  "Premature": "confirm too soon",
  "Confirm": "reach confirmation time",
  "Done": "finish"
};
export const step = action => labels[action];
