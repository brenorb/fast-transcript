export const title = "Protect an active microphone clip";
export const state = v => v.phase;
const labels = {
  "Start": "send start",
  "Open": "microphone opens",
  "Again": "send another start",
  "Reject": "report a nonfatal error",
  "Replace": "try to open another clip",
  "Stop": "send stop",
  "Complete": "finish transcription",
  "Cancel": "discard the active clip",
  "Done": "finish"
};
export const step = action => labels[action];
