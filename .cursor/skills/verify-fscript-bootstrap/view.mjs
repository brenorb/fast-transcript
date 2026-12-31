export const title = "Open media while the app starts";
export const state = v => v.phase;
const labels = {
  "Drop": "open a file before setup finishes",
  "Error": "helper check fails",
  "Retain": "retain pending input",
  "Dispatch": "schedule after failure",
  "Ready": "finish setup and schedule the job",
  "Done": "finish"
};
export const step = action => labels[action];
