export const title = "Read earlier speech while recording";
export const state = v => v.phase;
const labels = {
  "Grow": "receive more words",
  "Run": "no movement detected",
  "Gesture": "scroll up before the queued action",
  "Check": "detect the gesture",
  "Override": "jump despite the gesture",
  "Resume": "return to the bottom",
  "NextSample": "reach the bottom"
};
export const step = action => labels[action];
