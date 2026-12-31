export const title = "Associate speaker replies with audio";
export const state = v => v.phase;
const labels = {
  "ReadyEvent": "helper loads",
  "Send": "send a window of audio",
  "Correct": "receive the matching cursor",
  "Old": "receive a different cursor",
  "Reject": "report a protocol error",
  "Wrong": "apply stale turns",
  "Done": "finish"
};
export const step = action => labels[action];
