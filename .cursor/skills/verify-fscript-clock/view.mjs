export const title = "Align device time";
export const state = v => v.phase;
const labels = {
  "Back": "device time jumps back",
  "Gap": "device time jumps forward",
  "Normal": "timestamp is continuous",
  "Reject": "report recoverable failure",
  "Ignore": "use the earlier timestamp",
  "Done": "finish"
};
export const step = action => labels[action];
