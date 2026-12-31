export const title = "Accept a call once";
export const state = v => v.suppressed ? "Recording suppressed" :
  !v.active ? "Waiting for call" : v.consumed ? "Episode consumed" : "Offer available";
export const step = action => ({
  Observe: "confirm a new call", Unknown: "no confirmed app but input remains",
  Absent: "confirm all input ended", Accept: "accept the offer",
  Suppress: "suppress capture", Repeat: "observe unchanged activity"
})[action];
