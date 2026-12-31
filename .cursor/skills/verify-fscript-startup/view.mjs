export const title = "Resolve app startup once";
export const state = v => v.phase;
const labels = {
  "Reject": "another instance owns the lease",
  "Grant": "this app owns the lease",
  "Ignore": "ignore a second decision",
  "Change": "overwrite the decision",
  "Done": "finish"
};
export const step = action => labels[action];
