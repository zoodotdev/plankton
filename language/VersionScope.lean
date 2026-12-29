namespace Plankton.VersionScope

/-- Project a scope's history onto one immutable owner token. A token can
leave and re-enter when a caller rewinds or switches branches. -/
inductive Action where
  | start | stop | keep | idle
  deriving DecidableEq, Repr

def transition : Bool → Bool → Action
  | false, true => .start
  | true, false => .stop
  | true, true => .keep
  | false, false => .idle

def trace (active : Bool) : List Bool → List Action
  | [] => []
  | next :: rest => transition active next :: trace next rest

theorem retained (rest : List Bool) :
    trace true (true :: rest) = .keep :: trace true rest := rfl

theorem leaveAndReturn (rest : List Bool) :
    trace true (false :: true :: rest) = .stop :: .start :: trace true rest := rfl

/-- The balance of successful starts and cleanup calls is exactly the final
membership bit, even for histories containing repeats and backward jumps. -/
theorem balance (active : Bool) (history : List Bool) :
    active.toNat + (trace active history).count .start =
    (trace active history).count .stop + (history.getLast?.getD active).toNat := by
  induction history generalizing active with
  | nil => simp [trace]
  | cons next rest ih =>
    specialize ih next
    cases rest <;> cases active <;> cases next <;>
      simp [trace, transition, List.count_cons, List.getLast?_cons] at * <;> omega

theorem closed (history : List Bool) :
    let actions := trace false (history ++ [false])
    actions.count .start = actions.count .stop := by
  simpa using balance false (history ++ [false])

theorem repeatedClose (rest : List Bool) :
    trace false (false :: rest) = .idle :: trace false rest := rfl

/-- Processing history in chunks preserves every action when the scope
carries forward the last membership bit, including across empty chunks. -/
theorem resume (active : Bool) (past future : List Bool) :
    trace active (past ++ future) =
      trace active past ++ trace (past.getLast?.getD active) future := by
  induction past generalizing active with
  | nil => simp [trace]
  | cons next rest ih =>
    simp only [List.cons_append, trace, ih]
    cases rest <;> simp [List.getLast?_cons]


/-- Zero denotes absence. The other two choices revisit distinct immutable
values of the same owner. Closing is included in every history. -/
def histories : Nat → List (List Nat)
  | 0 => [[0]]
  | n+1 => [0,1,2].flatMap fun token => (histories n).map (token :: ·)

def counts (history : List Nat) (token : Nat) :=
  let actions := trace false (history.map (· == token))
  [actions.count .start, actions.count .stop]

end Plankton.VersionScope
