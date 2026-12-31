export const title = "Prevent overlapping automatic sessions";
export const state = v => v.phase;
const labels = {
  "First": "accept one episode",
  "NextOffer": "accept another before exit",
  "Reject": "reject overlapping episodes",
  "Replace": "overwrite the active session",
  "Exit": "finish the episode",
  "Done": "finish"
};
export const step = action => labels[action];
