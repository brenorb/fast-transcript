export const title = "Use calendar names with permission";
export const state = v => v.phase;
const labels = {
  "Off": "preference is off",
  "On": "preference is on",
  "Skip": "keep the recording name",
  "Leak": "read events with retained access",
  "Denied": "calendar permission is absent",
  "Granted": "full calendar access is available",
  "Match": "find a matching event",
  "Miss": "keep the default name",
  "Done": "finish"
};
export const step = action => labels[action];
