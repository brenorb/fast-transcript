export const title = "Cancel while the helper launches";
export const state = v => v.phase;
const labels = {
  "Early": "cancel before the PID is registered",
  "Start": "register the PID",
  "Cancel": "cancel a running helper",
  "Finish": "helper finishes",
  "Forward": "register PID and send termination",
  "Miss": "lose the early cancellation",
  "Stop": "observe worker exit",
  "Done": "finish"
};
export const step = action => labels[action];
