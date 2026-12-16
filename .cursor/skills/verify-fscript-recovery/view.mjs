export const title = "Recover an interrupted meeting";
export const state = v => v.phase;
const labels = {
  "Stopped": "read a stopped manifest",
  "Interrupted": "read an interrupted manifest",
  "Abandoned": "find an abandoned active recording",
  "Leave": "return the existing manifest",
  "Skip": "return the existing manifest",
  "Rewrite": "repair a stopped session",
  "Repeat": "repair again",
  "Save": "publish recovered frame counts",
  "Done": "finish"
};
export const step = action => labels[action];
