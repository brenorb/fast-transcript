export const title = "Detect a truncated event";
export const state = v => v.phase;
const labels = {
  "Read": "receive part of an event",
  "Delimiter": "receive newline",
  "End": "close the stream",
  "Reject": "close without newline",
  "Miss": "ignore remaining bytes",
  "Done": "finish"
};
export const step = action => labels[action];
