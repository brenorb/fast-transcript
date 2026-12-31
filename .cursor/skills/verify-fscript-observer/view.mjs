export const title = "Replay meeting edits once";
export const state = v => v.phase;
const labels = {
  "Update": "receive the next edit",
  "Apply": "render the change",
  "Duplicate": "receive the same sequence again",
  "Ignore": "skip the observed prefix",
  "Repeat": "try to process it again",
  "Done": "finish"
};
export const step = action => labels[action];
