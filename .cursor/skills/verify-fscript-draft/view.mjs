export const title = "Stabilize live words";
export const state = v => v.phase;
const labels = {
  "Hear": "recognize one word",
  "Reflow": "only the paragraph changes",
  "Wrong": "promote on reformat",
  "Agree": "later audio confirms the word",
  "Revise": "revise the word",
  "Done": "finish"
};
export const step = action => labels[action];
