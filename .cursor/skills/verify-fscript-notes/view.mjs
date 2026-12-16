export const title = "Create notes from a transcript";
export const state = v => v.phase;
const labels = {
  "Start": "choose Create notes",
  "Timeout": "agent times out",
  "ExitBad": "agent exits with an error",
  "ExitOk": "agent exits successfully",
  "Reject": "report failure",
  "Ignore": "read a failed response",
  "Empty": "response is blank or unreadable",
  "Save": "save nonempty notes",
  "Done": "finish"
};
export const step = action => labels[action];
