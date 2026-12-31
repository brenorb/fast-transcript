export const title = "Share one stop time across both tracks";
export const state = v => v.first !== v.cutoff ? "Stop time replaced" :
  !v.first ? "Recording" : v.microphone && v.system ? "Both tracks aligned" :
  v.microphone ? "Microphone stopped" : v.system ? "System audio stopped" : "Stop time fixed";
export const step = action => ({
  First: "request stop", Second: "request stop again", ReadMic: "read microphone cutoff",
  ReadSystem: "read system cutoff", Done: "finish"
})[action];
