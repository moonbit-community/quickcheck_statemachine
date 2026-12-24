///|
// A failed compound condition should retain the annotation on the failing
// predicate.
test "logic reports annotated counterexamples" {
  let logic = @quickcheck_statemachine.logic_and(
    @quickcheck_statemachine.Logic::top(),
    @quickcheck_statemachine.Logic::boolean(false).annotate("expected failure"),
  )
  assert_true(logic.eval() == false)
  guard logic.check() is Fails(counterexample) else {
    fail("expected logic failure")
  }
  assert_eq(counterexample.messages.length(), 2)
  assert_eq(counterexample.messages[0], "expected failure")
}
