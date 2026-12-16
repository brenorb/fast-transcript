export const title = "Coalesce live paragraph changes";
export const state = v => v.phase;
const labels = {
  "Reflow": "speaker or paragraph changes",
  "Queue": "schedule a delayed refresh",
  "Replace": "retain the latest change",
  "Duplicate": "queue another timer",
  "Fire": "deadline displays the newest text",
  "Finish": "completion cancels the draft",
  "Done": "finish"
};
export const step = action => labels[action];
