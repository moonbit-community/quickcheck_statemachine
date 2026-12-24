///|
// Synchronous replay visits the prefix, then the left branch, then the right.
test "parallel commands linearise deterministically" {
  let first = @quickcheck_statemachine.Command::{
    command: CounterIncr,
    response: CounterIncrDone,
    vars: [],
  }
  let second = @quickcheck_statemachine.Command::{
    command: CounterGet,
    response: CounterGot(1),
    vars: [],
  }
  let parallel = @quickcheck_statemachine.ParallelCommands::{
    prefix: { commands: [first], },
    left: { commands: [second], },
    right: { commands: [], },
  }
  guard @quickcheck_statemachine.linearise(parallel) is Some(commands) else {
    fail("expected deterministic linearization")
  }
  assert_eq(commands.length(), 2)
}
