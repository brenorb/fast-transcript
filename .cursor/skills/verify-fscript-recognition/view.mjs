export const title = "Commit speech only behind the stable boundary";
export const state = v => v.phase;
const labels = {
  "Stable": "reach stable audio",
  "Quiet": "verify silence",
  "Ahead": "speech extends beyond the stable boundary",
  "Wait": "wait for more audio",
  "Early": "commit early",
  "Done": "finish"
};
export const step = action => labels[action];
