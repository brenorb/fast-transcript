export const title = "Finish a fragmented audio stream";
export const state = v => v.phase;
const labels = {
  "First": "receive one byte",
  "Second": "receive the next byte",
  "Reject": "end with one pending byte",
  "Discard": "ignore the unmatched byte",
  "Finish": "end on a sample boundary",
  "Done": "finish"
};
export const step = action => labels[action];
