export const title = "Check Accessibility without prompting";
export const state = v => v.phase;
const labels = {
  "Granted": "access is already available",
  "Inspect": "read denied status",
  "Leave": "return current status",
  "Surprise": "ask during passive check",
  "Ask": "explicitly request missing access",
  "Grant": "recheck shows access",
  "Refuse": "recheck still denies access",
  "Done": "finish"
};
export const step = action => labels[action];
