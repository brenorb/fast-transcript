export const title = "Notarize a Mac archive";
export const state = v => v.phase;
const labels = {
  "Accept": "notary accepts the build",
  "Deny": "notary rejects the build",
  "Proceed": "attach the approval",
  "Reject": "report rejection",
  "Ignore": "ignore rejection",
  "Validate": "validate the ticket and assess the app",
  "Done": "finish"
};
export const step = action => labels[action];
