export const title = "Read a completed transcript for notes";
export const state = v => v.phase;
const labels = {
  "Complete": "read a completion",
  "Update": "read an update with a result field",
  "Reject": "require a completed event",
  "Mistake": "accept the update",
  "Done": "finish"
};
export const step = action => labels[action];
