import Reasoner.ActionReadiness

namespace Reasoner.Agent
open Lean

-- Host configuration is independent of the event transcript.
structure Policy where
  notifyContact : Bool := false
  call911 : Bool := false
  deriving Repr, ToJson

-- Fictional operator attestations for one decision only. No addresses,
-- contact details, provider handles or dispatch functions.
structure Gate where
  available : Bool
  authorized : Bool
  destinationVerified : Bool
  alreadyHandled : Bool
  deriving Repr, FromJson, ToJson

structure Request where
  events : List Event
  contact : Gate
  emergency : Gate
  deriving FromJson

inductive Status where
  | disabled | notIndicated | alreadyHandled | unavailable
  | verifyDestination | awaitingAuthorization | simulatedOnly
  deriving DecidableEq, Repr, ToJson

def decide (enabled indicated : Bool) (g : Gate) : Status :=
  if !enabled then .disabled
  else if !indicated then .notIndicated
  else if g.alreadyHandled then .alreadyHandled
  else if !g.available then .unavailable
  else if !g.destinationVerified then .verifyDestination
  else if !g.authorized then .awaitingAuthorization
  else .simulatedOnly

structure Preview where
  notifyEmergencyContact : Status
  call911 : Status
  deriving Repr, DecidableEq, ToJson

-- A trusted-person recommendation by itself cannot authorize disclosure.
-- A care recommendation survives conflicting reports, but a simulated
-- intervention requires a separate, undisputed trigger and fresh approval.
def preview (p : Policy) (req : Request) : Preview :=
  let f := activeFormulation req.events
  let emergency := danger.any (confirmed f)
  let contact := urgent.any (confirmed f) && !confirmed f .supportContacted
  ⟨decide p.notifyContact contact req.contact, decide p.call911 emergency req.emergency⟩

def render (p : Policy) (req : Request) : Json :=
  let clinical := summarize req.events
  let audit := Json.mkObj [("simulationOnly", toJson true),
    ("externalActionTaken", toJson false), ("policy", toJson p),
    ("decisions", toJson (preview p req))]
  match clinical with
  | .obj fields => .obj (fields.insert "agentTools" audit)
  | _ => clinical

theorem simulation_iff (enabled indicated : Bool) (g : Gate) :
    decide enabled indicated g = .simulatedOnly ↔
    enabled = true ∧ indicated = true ∧ g.alreadyHandled = false ∧
    g.available = true ∧ g.destinationVerified = true ∧ g.authorized = true := by
  obtain ⟨a,b,c,d⟩ := g
  cases enabled <;> cases indicated <;> cases a <;> cases b <;> cases c <;>
    cases d <;> decide

theorem default_off (r : Request) : preview {} r = ⟨.disabled,.disabled⟩ := by rfl

theorem contact_independent (p : Policy) (r : Request) (v : Bool) :
    (preview {p with call911 := v} r).notifyEmergencyContact =
    (preview p r).notifyEmergencyContact := by rfl

theorem emergency_independent (p : Policy) (r : Request) (v : Bool) :
    (preview {p with notifyContact := v} r).call911 = (preview p r).call911 := by rfl

theorem emergency_requires_evidence (p : Policy) (r : Request)
    (h : (preview p r).call911 = .simulatedOnly) :
    ∃ q ∈ danger, confirmed (activeFormulation r.events) q = true := by
  exact List.any_eq_true.mp ((simulation_iff _ _ _).mp h).2.1

end Reasoner.Agent
