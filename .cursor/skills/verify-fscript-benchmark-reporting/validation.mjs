export const title = "Can a benchmark pass without running a case?";
export const state = v => v.phase === "failed" ? "Rejected" :
  (v.cases ? "One case" : "Empty suite") + ({read:" submitted",checked:" accepted",written:" reported"})[v.phase];
export const step = (a,from,to) => ({
  Validate: to.phase === "failed" ? "protocol mismatch" : "protocol matches",
  Write:"write validation report", Done:"finish"
})[a];
