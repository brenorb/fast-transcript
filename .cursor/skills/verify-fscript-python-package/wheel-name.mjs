export const title = "Can the installed command find its binary?";
export const state = ({b}) => b.phase === "finished"
  ? (b.expectedName ? "Launcher present" : "Launcher missing")
  : ({inspect:"Check version", stage:"Version accepted", build:"Files staged", failed:"Build stopped"})[b.phase];
export const step = (a,from,to) => ({
  Inspect: to.b.phase === "failed" ? "binary missing or invalid" : "version matches",
  Stage: "copy the supplied filename", Build: to.b.expectedName ? "use expected name" : "use renamed binary",
  Fail: "build fails", Done:"finish"
})[a];
