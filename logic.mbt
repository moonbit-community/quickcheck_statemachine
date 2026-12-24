///|
/// Messages explaining why a condition failed.
#derive(Eq, Debug)
pub(all) struct Counterexample {
  messages : Array[String]
}

///|
pub extend Counterexample with Eq::{not_equal, equal}

///|
pub extend Counterexample with Debug::{to_repr}

///|
/// Result of evaluating a logical condition with diagnostics preserved.
#derive(Eq, Debug)
pub(all) enum LogicValue {
  Holds
  Fails(Counterexample)
}

///|
pub extend LogicValue with Eq::{not_equal, equal}

///|
pub extend LogicValue with Debug::{to_repr}

///|
/// A condition that keeps predicate names and annotations. Use these to explain
/// a failed precondition, postcondition or invariant in a counterexample.
#derive(Eq, Debug)
pub(all) enum Logic {
  // Always true.
  Top
  // Always false.
  Bot
  // A plain Boolean when no diagnostic name is needed.
  Boolean(Bool)
  // Report the predicate name when the value is false.
  Predicate(name~ : String, value~ : Bool)
  // Both operands must hold. Failure messages from both sides are preserved.
  And(Logic, Logic)
  // At least one operand must hold. If both fail, both explanations are kept.
  Or(Logic, Logic)
  // Fails when the premise holds and the conclusion fails.
  Implies(Logic, Logic)
  // Fails when the inner condition holds.
  Not(Logic)
  // Adds context around a child predicate without changing its truth value.
  Annotate(message~ : String, logic~ : Logic)
}

///|
pub extend Logic with Eq::{not_equal, equal}

///|
pub extend Logic with Debug::{to_repr}

///|
/// Constructor for an always-true condition.
pub fn Logic::top() -> Logic {
  Top
}

///|
/// Constructor for an always-false condition.
pub fn Logic::bot() -> Logic {
  Bot
}

///|
/// Lifts a plain Boolean into `Logic`.
pub fn Logic::boolean(value : Bool) -> Logic {
  Boolean(value)
}

///|
/// Builds a named predicate whose name appears in counterexamples when false.
pub fn Logic::predicate(name~ : String, value~ : Bool) -> Logic {
  Predicate(name~, value~)
}

///|
/// Adds a diagnostic frame around an existing condition.
pub fn Logic::annotate(self : Logic, message : String) -> Logic {
  Annotate(message~, logic=self)
}

///|
/// Evaluates the condition as a Boolean, discarding diagnostic information.
pub fn Logic::eval(self : Logic) -> Bool {
  match self {
    Top => true
    Bot => false
    Boolean(value) => value
    Predicate(value~, ..) => value
    And(left, right) => left.eval() && right.eval()
    Or(left, right) => left.eval() || right.eval()
    Implies(left, right) => !left.eval() || right.eval()
    Not(logic) => !logic.eval()
    Annotate(logic~, ..) => logic.eval()
  }
}

///|
// Keep messages in the same left-to-right order as the predicates.
fn merge_messages(left : Array[String], right : Array[String]) -> Array[String] {
  let messages = left.copy()
  for message in right {
    messages.push(message)
  }
  messages
}

///|
// Collect messages from the branches that explain the failure.
fn logic_failure_messages(logic : Logic) -> Array[String] {
  match logic {
    Top => []
    Bot => ["logic is false"]
    Boolean(value) => if value { [] } else { ["boolean predicate is false"] }
    Predicate(name~, value~) => if value { [] } else { [name] }
    And(left, right) => {
      let left_messages = logic_failure_messages(left)
      let right_messages = logic_failure_messages(right)
      merge_messages(left_messages, right_messages)
    }
    Or(left, right) =>
      if left.eval() || right.eval() {
        []
      } else {
        merge_messages(
          logic_failure_messages(left),
          logic_failure_messages(right),
        )
      }
    Implies(left, right) =>
      if !left.eval() || right.eval() {
        []
      } else {
        merge_messages(
          ["implication consequent is false"],
          logic_failure_messages(right),
        )
      }
    Not(logic) => if logic.eval() { ["negated predicate is true"] } else { [] }
    Annotate(message~, logic~) =>
      if logic.eval() {
        []
      } else {
        let messages = [message]
        for child in logic_failure_messages(logic) {
          messages.push(child)
        }
        messages
      }
  }
}

///|
/// Converts a failed condition into a structured counterexample.
pub fn Logic::counterexample(self : Logic) -> Counterexample {
  { messages: logic_failure_messages(self), }
}

///|
/// Evaluates the condition and preserves diagnostics on failure.
pub fn Logic::check(self : Logic) -> LogicValue {
  if self.eval() {
    Holds
  } else {
    Fails(self.counterexample())
  }
}

///|
/// Requires both conditions to hold.
pub fn logic_and(left : Logic, right : Logic) -> Logic {
  And(left, right)
}

///|
/// Requires at least one condition to hold.
pub fn logic_or(left : Logic, right : Logic) -> Logic {
  Or(left, right)
}

///|
/// Requires the conclusion whenever the premise holds.
pub fn logic_implies(left : Logic, right : Logic) -> Logic {
  Implies(left, right)
}

///|
/// Reverses the truth value of a condition.
pub fn logic_not(logic : Logic) -> Logic {
  Not(logic)
}
