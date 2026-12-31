export const title = "Apply a live transcript update";
export const state = v => v.phase;
const labels = {
  "Fresh": "receive a matching change",
  "Late": "receive a delayed change",
  "Apply": "replace the affected paragraphs",
  "Reject": "preserve the displayed revision",
  "Wrong": "apply old offsets",
  "Done": "finish"
};
export const step = action => labels[action];
