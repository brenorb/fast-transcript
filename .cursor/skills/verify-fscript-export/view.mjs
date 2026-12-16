export const title = "Export a saved document";
export const state = v => v.phase;
const labels = {
  "Open": "choose Export",
  "Cancel": "cancel the panel",
  "Confirm": "choose a destination",
  "Compete": "another job starts",
  "Reject": "confirm while busy",
  "Overlap": "confirm during another job",
  "Begin": "workspace is idle",
  "Finish": "write the file",
  "Fail": "write fails",
  "Done": "finish"
};
export const step = action => labels[action];
