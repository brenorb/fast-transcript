export const title = "Finish only after saving audio";
export const state = v => v.phase;
const labels = {
  "Load": "load the model",
  "SaveFirst": "save or restore the audio",
  "Save": "save or restore the audio",
  "LoadAfter": "load the model",
  "Premature": "receive completion before saved audio",
  "AcceptEarly": "accept early completion",
  "Finish": "receive the result",
  "Fail": "recognition fails",
  "Done": "finish"
};
export const step = action => labels[action];
