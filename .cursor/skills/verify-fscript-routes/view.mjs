export const title = "Recover a meeting audio device";
export const state = v => v.phase;
const labels = {
  "Disconnect": "lose the device",
  "Return": "device returns without new audio",
  "Poll": "wait for more frames",
  "Premature": "declare recovery at equality",
  "Append": "append past both boundaries",
  "Resume": "save the reconnection",
  "Done": "finish"
};
export const step = action => labels[action];
