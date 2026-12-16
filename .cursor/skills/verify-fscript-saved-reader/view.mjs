export const title = "Search a saved transcript";
export const state = v => v.phase;
const labels = {
  "Scroll": "scroll freely",
  "Sheet": "open a save panel",
  "Search": "press Command F",
  "Blocked": "try Find during export",
  "Steal": "route Find to the document",
  "Done": "finish"
};
export const step = action => labels[action];
