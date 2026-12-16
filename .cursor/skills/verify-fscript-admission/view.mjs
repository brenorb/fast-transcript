export const title = "Stop automatic recording during admission";
export const state = v => v.phase;
const labels = {
  "Offer": "receive an offer",
  "Stop": "disable watching during reservation",
  "Busy": "workspace is unavailable",
  "Reserve": "workspace grants access",
  "Drop": "release the reservation",
  "Late": "accept the late reservation",
  "Done": "finish"
};
export const step = action => labels[action];
