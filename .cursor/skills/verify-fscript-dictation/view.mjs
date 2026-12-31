export const title = "Hold to dictate";
export const state = v => v.phase;
const labels = {
  "Press": "hold the shortcut",
  "Release": "release before the worker is ready",
  "Deny": "deny microphone access",
  "Ready": "worker becomes ready",
  "Wait": "worker becomes ready",
  "Late": "worker starts after release",
  "Opened": "microphone opens",
  "Early": "release before microphone opens",
  "Ack": "microphone opens and stops",
  "Stop": "release the shortcut",
  "Complete": "receive the result",
  "Done": "finish"
};
export const step = action => labels[action];
