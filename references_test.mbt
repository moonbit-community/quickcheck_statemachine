///|
// Rebuilding a program must allocate variables in the same order.
test "gensym fresh vars are monotonic" {
  let gen = @quickcheck_statemachine.GenSym::new()
  let (first, gen) = gen.fresh()
  let (second, _) = gen.fresh()
  assert_eq(first.id, 0)
  assert_eq(second.id, 1)
}
