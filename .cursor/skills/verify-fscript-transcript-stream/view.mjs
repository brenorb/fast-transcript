export const title = "Keep media jobs separate";
export const state = v => v.phase;
const labels = {
  "Start": "receive the first job ID",
  "Update": "receive matching text",
  "Mix": "receive another job ID",
  "Reject": "discard mismatched update",
  "Wrong": "use unrelated words",
  "Done": "finish"
};
export const step = action => labels[action];
