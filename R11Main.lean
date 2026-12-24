import R11c
open Reasoner

/-- `r11c --profile ID PATH [REVIEW ESTABLISH SOLO DETAIL]`: thresholds in basis points; the API passes explicit R11g values. -/
def main (args : List String) : IO Unit := do
  match args with
  | ["--profile", id, path] => R11c.run {review := 2000, establish := 6000, ordered := by omega} id path
  | ["--profile", id, path, r, e, solo, detail] =>
    let r := r.toNat!; let e := e.toNat!
    if h : r ≤ e then R11c.run {review := r, establish := e, ordered := h, solo := solo.toNat!, detail := detail.toNat!} id path
    else throw (IO.userError "review must not exceed establish")
  | _ => throw (IO.userError "usage: r11c --profile ID PATH [REVIEW ESTABLISH SOLO DETAIL]")
