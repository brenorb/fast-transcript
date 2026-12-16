export const title = "Launch a single desktop owner";
export const state = v => v.phase;
const labels = {
  "First": "obtain the free lock",
  "Other": "another instance holds the lock",
  "Deny": "lock is busy",
  "Skip": "skip the lock",
  "Done": "finish"
};
export const step = action => labels[action];
