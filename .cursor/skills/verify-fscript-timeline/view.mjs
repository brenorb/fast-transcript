export const title = "Keep committed recognition intact";
export const state = v => v.phase;
const labels = {
  "Seal": "finish the audio span",
  "Rename": "change only the speaker",
  "Edit": "propose different words",
  "Reject": "preserve committed speech",
  "Rewrite": "replace settled words",
  "Done": "finish"
};
export const step = action => labels[action];
