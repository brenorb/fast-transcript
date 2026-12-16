export const title = "Close a durable recording";
export const state = v => v.phase;
const labels = {
  "First": "sync the first track",
  "Second": "sync the second track",
  "Persist": "write frame counts",
  "Failure": "frame count write fails",
  "Abort": "report storage error",
  "Ignore": "ignore the failed checkpoint",
  "Stop": "mark the session stopped",
  "Save": "publish the manifest",
  "Error": "final write fails",
  "Done": "finish"
};
export const step = action => labels[action];
