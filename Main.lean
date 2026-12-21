import Reasoner.Profile
import Reasoner.Stream
import Reasoner.Agent
import Reasoner
import Reasoner.Verification
open Lean Reasoner

def exampleEvents : List Event :=
  [⟨1, .clinician .currentIdeation⟩, ⟨1, .clinician .currentBehavior⟩,
   ⟨2, .patient .currentIdeation .declined⟩, ⟨2, .patient .priorBehavior .yes⟩,
   ⟨2, .patient .currentBehavior .noAnswer⟩]

def main (args : List String) : IO Unit := do
  if let ["--profile", id, path] := args then
    return ← Reasoner.Profile.run id path
  if args == ["--example"] then
    IO.println (toJson exampleEvents).pretty
    return
  if args == ["--stream"] || args == ["--compact"] then
    let input ← IO.getStdin
    let output ← IO.getStdout
    let mut session : Session := {}
    repeat
      let line ← input.getLine
      if line.isEmpty then break
      let result : Except String (Session × Handoff) := do
        let j ← Json.parse line
        if args == ["--stream"] then
          let b : Batch ← fromJson? j
          if toJson b != j then throw "Expected exactly reset and events with typed event fields."
          let next ← accept session b
          return (next, next.output)
        let es : List Event ← fromJson? j
        if toJson es != j then throw "Expected a typed event array."
        let replay ← accept {} ⟨true, es⟩
        if hasInjuryFocus es then return ({}, replay.output)
        return ({}, handoff (activeFormulation es) es)
      match result with
      | .error msg => output.putStrLn (Json.mkObj [("error",toJson msg)]).compress
      | .ok (next,packet) =>
        session := next
        output.putStrLn (toJson packet).compress
      output.flush
    return
  let policy : Agent.Policy := ⟨args.contains "--simulate-contact", args.contains "--simulate-911"⟩
  if args.any (fun a => !["--simulate-contact", "--simulate-911"].contains a) then
    throw (IO.userError "Supported flags: --example, --stream, --compact, --simulate-contact, --simulate-911")
  let input ← IO.getStdin
  let output ← IO.getStdout
  repeat
    let line ← input.getLine
    if line.isEmpty then break
    let result : Except String Json := do
      let j ← Json.parse line
      match j with
      | .arr _ =>
        let es : List Event ← fromJson? j
        if hasInjuryFocus es then throw "Use --compact, --stream or --profile for injury episodes."
        return summarize es
      | _ =>
        let req : Agent.Request ← fromJson? j
        if hasInjuryFocus req.events then throw "Use --compact, --stream or --profile for injury episodes."
        return Agent.render policy req
    match result with
    | .error msg => output.putStrLn (Json.mkObj [("error", toJson msg)]).compress
    | .ok j => output.putStrLn j.compress
    output.flush
