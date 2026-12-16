export const title = "Transcribe a file or link";
export const state = v => v.phase;
const labels = {
  "Start": "choose Transcribe",
  "Ready": "worker becomes ready",
  "Update": "read partial words",
  "More": "receive more words",
  "Cancel": "press Cancel",
  "Retain": "worker exits after cancellation",
  "Late": "accept late success",
  "Complete": "receive result and successful exit",
  "Fail": "worker exits with an error",
  "Done": "finish"
};
export const step = action => labels[action];
