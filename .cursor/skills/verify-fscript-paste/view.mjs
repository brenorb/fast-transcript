export const title = "Paste into the original app";
export const state = v => v.phase !== "Copied" ? v.phase :
  v.replaced ? "Clipboard replaced" : !v.focused ? "Different app active" :
  v.held ? "Waiting for keys" : "Ready to check";
export const step = (action, from, to) => ({
  Replace: "copy another item", SwitchApp: "switch apps", Release: "release shortcut",
  ChangeAccess: "permission changes", Cancel: "cancel the pending paste",
  Timeout: "wait expires", Check: to.phase === "Paste requested" ? "request paste" : "recheck fails",
  Done: "finish"
})[action];
