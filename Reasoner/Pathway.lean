import Reasoner.Relations

namespace Reasoner

def confirmed (f : Formulation) (q : Topic) : Bool :=
  evidence (f q) == .affirmed && !(f q).pending &&
    (f q).replySinceRequest.map Prod.snd == some .yes

def pathSources (f : Formulation) (status : LinkStatus) : List Topic :=
  if confirmed f .entrapment then
    [Topic.defeat, .humiliation].filter fun q =>
      confirmed f q && (f q).links.any fun l => l.period == .current && l.status == status &&
        (l.relation == .defeatEntrapment || l.relation == .humiliationEntrapment)
  else []

def motivational (f : Formulation) := !(pathSources f .confirmed).isEmpty

def clinicalLinks (f : Formulation) : List Link :=
  [Topic.defeat, .humiliation, .availableSupport, .feltBelonging, .valuedResponsibilities,
    .effectiveCoping, .copingDifficulty].flatMap fun q => (f q).links

def strained (f : Formulation) (label : String) : Bool :=
  (clinicalLinks f).any fun x => x.label == label && x.relation == .strain &&
    x.period == .current && x.status != .withdrawn

def usableLink (f : Formulation) (l : Link) : Bool :=
  l.status == .confirmed && l.period == .current &&
    [Relation.support,.connection,.meaning].contains l.relation &&
    !strained f l.label &&
    (f l.relation.indexTopic).noAt.isNone && !(f l.relation.indexTopic).pending

theorem entrapment_required (f : Formulation) (h : motivational f = true) :
    confirmed f .entrapment = true := by
  by_cases hx : confirmed f .entrapment = true
  · exact hx
  · simp [motivational, pathSources, hx] at h

theorem link_never_asserts_evidence (s : Slot) (l : Link) :
    evidence (applySpeech s ⟨l.turn,.link l.label l.relation l.status l.period⟩) =
    evidence s := by rfl

theorem only_confirmed_strengths (f : Formulation) (l : Link) (h : usableLink f l = true) :
    l.status = .confirmed ∧ l.period = .current := by
  simp only [usableLink, Bool.and_eq_true, beq_iff_eq] at h
  exact h.1.1.1.1

theorem strained_not_reinforced (f : Formulation) (l : Link) (h : strained f l.label = true) :
    usableLink f l = false := by simp [usableLink,h]

theorem pathway_needs_source (f : Formulation) (h : motivational f = true) :
    confirmed f .defeat = true ∨ confirmed f .humiliation = true := by
  by_cases a : confirmed f .defeat = true
  · exact Or.inl a
  by_cases b : confirmed f .humiliation = true
  · exact Or.inr b
  simp [motivational, pathSources, entrapment_required f h, a, b] at h

end Reasoner
