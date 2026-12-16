export const title = "Select part of a recording";
export const state = v => v.phase;
const labels = {
  "Bounds": "enter start and end",
  "Last": "choose a trailing duration",
  "Mix": "enter a start and trailing duration",
  "Reject": "report the conflict",
  "Ignore": "ignore one of the inputs",
  "Resolve": "resolve against known duration",
  "Done": "finish"
};
export const step = action => labels[action];
