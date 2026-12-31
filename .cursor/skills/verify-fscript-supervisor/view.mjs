export const title = "Stop a supervised recording";
export const state = v => v.phase;
const labels = {
  "Interrupt": "press Control C once",
  "Grace": "allow the worker to finish",
  "TooSoon": "terminate on first interrupt",
  "Exit": "worker finishes",
  "Cancel": "press Control C again",
  "Done": "finish"
};
export const step = action => labels[action];
