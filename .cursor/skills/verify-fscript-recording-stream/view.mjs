export const title = "Match each clip to its result";
export const state = v => v.phase;
const labels = {
  "Ready": "worker is ready",
  "Record": "start first clip",
  "Release": "stop the clip",
  "Correct": "receive its result",
  "Mismatch": "receive another clip result",
  "Reject": "reject inactive ID",
  "Wrong": "deliver unrelated words",
  "Done": "finish"
};
export const step = action => labels[action];
