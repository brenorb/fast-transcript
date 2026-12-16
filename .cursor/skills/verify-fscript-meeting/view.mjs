export const title = "Start and stop a meeting";
export const state = v => v.phase;
const labels = {
  "Start": "choose Record meeting",
  "Early": "press Stop before readiness",
  "Abort": "worker becomes ready and is cancelled",
  "Late": "send start after stop",
  "Ready": "worker is ready",
  "Capture": "audio starts",
  "Stop": "press Stop",
  "Save": "close the recording",
  "Complete": "receive completion",
  "Exit": "worker exits successfully",
  "ErrorExit": "worker exits with an error",
  "Done": "finish"
};
export const step = action => labels[action];
