export const title = "Close the speaker analysis stream";
export const state = v => v.phase;
const labels = {
  "Input": "receive contiguous audio",
  "Close": "finish speaker analysis",
  "Reject": "reject later audio",
  "Late": "append after finish",
  "Done": "finish"
};
export const step = action => labels[action];
