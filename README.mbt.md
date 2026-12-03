# moonbit-community/quickcheck_statemachine

`quickcheck_statemachine` is a MoonBit library for testing stateful programs
with model-based properties. A test generates a whole program of commands,
executes it against a mutable system, and checks every response against a pure
model.

This library is useful when:

- valid operations depend on earlier operations;
- a bug only appears after a sequence of commands;
- the implementation has handles, ids, files, queues, counters, or other mutable
  state that is awkward to test with single examples.

## Example: Mutable References

As a first example, consider a tiny mutable-reference system. A program can
create a reference, read it, write it, and increment it. The implementation below
also has an optional logic bug: writing a value in `5..=10` stores `value + 1`
for that write.

### Commands And Responses

Generated programs cannot contain real references before execution starts.
Commands use `Ref[RefId]`: symbolic references during generation, and concrete
references when the program is executed.

```mbt check
///|
#derive(Eq, Debug)
struct RefId {
  id : Int32
}

///|
#derive(Eq, Debug)
enum Command {
  Create
  Read(@quickcheck_statemachine.Ref[RefId])
  Write(@quickcheck_statemachine.Ref[RefId], Int32)
  Increment(@quickcheck_statemachine.Ref[RefId])
}

///|
#derive(Eq, Debug)
enum Response {
  Created(@quickcheck_statemachine.Ref[RefId])
  ReadValue(Int32)
  Written
  Incremented
}
```

`Create` returns a reference. Its response may introduce a new symbolic
variable. Later commands can mention that variable. During execution it will be
looked up in the environment and replaced by the concrete `RefId`.

### The System Under Test

The implementation stores references in a mutable array. The `Bug` parameter is
there only to demonstrate that the property can find a bad implementation.

```mbt check
///|
#derive(Eq, Debug)
enum Bug {
  NoBug
  LogicBug
}

///|
#derive(Eq, Debug)
struct SystemEntry {
  id : Int32
  value : Int32
}

///|
#derive(Eq, Debug)
struct ReferenceSystem {
  refs : Array[SystemEntry]
  mut next_id : Int32
}
```

The helper functions are ordinary system operations. They only deal with
concrete ids.

```mbt check
///|
fn reference_id(reference : @quickcheck_statemachine.Ref[RefId]) -> Int32? {
  match reference {
    Concrete(ref_id) => Some(ref_id.id)
    Symbolic(_) => None
  }
}

///|
fn system_lookup(system : ReferenceSystem, id : Int32) -> Int32? {
  for entry in system.refs {
    if entry.id == id {
      return Some(entry.value)
    }
  }
  None
}

///|
fn system_update(system : ReferenceSystem, id : Int32, value : Int32) -> Unit {
  for index = 0; index < system.refs.length(); {
    if system.refs[index].id == id {
      system.refs[index] = { id, value, }
      return
    }
    continue index + 1
  }
}
```

`semantics` is the real command interpreter. In a larger test this is where you
would call a database, file system, service, or mutable data structure.

```mbt check
///|
fn semantics(
  bug : Bug,
  command : Command,
  system : ReferenceSystem,
) -> Response {
  match command {
    Create => {
      let id = system.next_id
      system.next_id += 1
      system.refs.push({ id, value: 0, })
      Created(Concrete({ id, }))
    }
    Read(reference) =>
      match reference_id(reference) {
        Some(id) =>
          match system_lookup(system, id) {
            Some(value) => ReadValue(value)
            None => ReadValue(0)
          }
        None => ReadValue(0)
      }
    Write(reference, value) =>
      match reference_id(reference) {
        Some(id) => {
          let stored = if bug == LogicBug && 5 <= value && value <= 10 {
            value + 1
          } else {
            value
          }
          system_update(system, id, stored)
          Written
        }
        None => Written
      }
    Increment(reference) =>
      match reference_id(reference) {
        Some(id) => {
          match system_lookup(system, id) {
            Some(value) => system_update(system, id, value + 1)
            None => ()
          }
          Incremented
        }
        None => Incremented
      }
  }
}
```

### The Model

The model is pure data. It says which references exist and what value each
reference should contain.

```mbt check
///|
#derive(Eq, Debug)
struct ModelEntry {
  reference : @quickcheck_statemachine.Ref[RefId]
  value : Int32
}

///|
#derive(Eq, Debug)
struct Model {
  refs : Array[ModelEntry]
}

///|
fn model_empty() -> Model {
  { refs: [], }
}
```

The model helpers are deliberately simple. They are not the implementation under
test; they are the specification used to check it.

```mbt check
///|
fn model_lookup(
  model : Model,
  reference : @quickcheck_statemachine.Ref[RefId],
) -> Int32? {
  for entry in model.refs {
    if entry.reference == reference {
      return Some(entry.value)
    }
  }
  None
}

///|
fn model_member(
  model : Model,
  reference : @quickcheck_statemachine.Ref[RefId],
) -> Bool {
  model_lookup(model, reference) is Some(_)
}

///|
fn model_update(
  model : Model,
  reference : @quickcheck_statemachine.Ref[RefId],
  value : Int32,
) -> Model {
  let refs = model.refs.copy()
  for index = 0; index < refs.length(); {
    if refs[index].reference == reference {
      refs[index] = { reference, value, }
      return { refs, }
    }
    continue index + 1
  }
  refs.push({ reference, value, })
  { refs, }
}
```

### Preconditions And Transitions

The precondition is the client contract. `Create` is always valid. Reads,
writes, and increments are valid only for references that are already present in
the model.

```mbt check
///|
fn precondition(
  model : Model,
  command : Command,
) -> @quickcheck_statemachine.Logic {
  let ok = match command {
    Create => true
    Read(reference) | Write(reference, _) | Increment(reference) =>
      model_member(model, reference)
  }
  @quickcheck_statemachine.Logic::predicate(name="known reference", value=ok)
}
```

The transition function advances the pure model. It is used during symbolic
program generation and concrete execution checking.

```mbt check
///|
fn transition(model : Model, command : Command, response : Response) -> Model {
  match (command, response) {
    (Create, Created(reference)) => model_update(model, reference, 0)
    (Read(_), ReadValue(_)) => model
    (Write(reference, value), Written) => model_update(model, reference, value)
    (Increment(reference), Incremented) =>
      match model_lookup(model, reference) {
        Some(value) => model_update(model, reference, value + 1)
        None => model
      }
    _ => model
  }
}
```

### Postconditions

Postconditions compare the concrete system response with the model. A `Read`
must return the current modeled value. A `Create` must create a reference whose
initial modeled value is zero.

```mbt check
///|
fn postcondition(
  model : Model,
  command : Command,
  response : Response,
) -> @quickcheck_statemachine.Logic {
  match (command, response) {
    (Create, Created(reference)) => {
      let next_model = transition(model, command, response)
      @quickcheck_statemachine.Logic::predicate(
        name="Create",
        value=model_lookup(next_model, reference) == Some(0),
      )
    }
    (Read(reference), ReadValue(value)) =>
      @quickcheck_statemachine.Logic::predicate(
        name="Read",
        value=model_lookup(model, reference) == Some(value),
      )
    (Write(_, _), Written) => @quickcheck_statemachine.Logic::top()
    (Increment(_), Incremented) => @quickcheck_statemachine.Logic::top()
    _ => @quickcheck_statemachine.Logic::bot()
  }
}
```

### Generation And Shrinking

The generator creates commands from the current symbolic model. If there are no
references yet, it must create one first. Once references exist, it can generate
any valid operation over one of them.

```mbt check
///|
fn choose_reference(
  model : Model,
  rng : @splitmix.RandomState,
) -> @quickcheck_statemachine.Ref[RefId] {
  let index = rng.next_positive_int() % model.refs.length()
  model.refs[index].reference
}

///|
fn generator(
  model : Model,
  size : Int32,
  rng : @splitmix.RandomState,
) -> Command? {
  ignore(size)
  if model.refs.length() == 0 {
    Some(Create)
  } else {
    match rng.next_positive_int() % 4 {
      0 => Some(Create)
      1 => Some(Read(choose_reference(model, rng)))
      2 =>
        Some(Write(choose_reference(model, rng), rng.next_positive_int() % 16))
      _ => Some(Increment(choose_reference(model, rng)))
    }
  }
}
```

The shrinker tries smaller writes. The library also performs dependency-aware
command deletion and remaps symbolic variables when possible.

```mbt check
///|
fn shrinker(_model : Model, command : Command) -> Array[Command] {
  match command {
    Write(reference, value) =>
      if value == 0 {
        []
      } else {
        [Write(reference, 0), Write(reference, value / 2)]
      }
    _ => []
  }
}
```

### Symbolic Responses

`mock` predicts symbolic responses during generation and shrinking. For `Create`
it allocates a fresh symbolic variable. For `Read` it returns the value from the
model. For `Write` and `Increment` it can return simple acknowledgements.

```mbt check
///|
fn mock(
  model : Model,
  command : Command,
  gen_sym : @quickcheck_statemachine.GenSym,
) -> (Response, @quickcheck_statemachine.GenSym) {
  match command {
    Create => {
      let (fresh_var, next_gen_sym) = gen_sym.fresh()
      (Created(Symbolic(fresh_var)), next_gen_sym)
    }
    Read(reference) =>
      match model_lookup(model, reference) {
        Some(value) => (ReadValue(value), gen_sym)
        None => (ReadValue(0), gen_sym)
      }
    Write(_, _) => (Written, gen_sym)
    Increment(_) => (Incremented, gen_sym)
  }
}

///|
fn response_vars(response : Response) -> Array[@quickcheck_statemachine.Var] {
  match response {
    Created(Symbolic(fresh_var)) => [fresh_var]
    _ => []
  }
}
```

Before execution, symbolic references must be reified into concrete references
using the environment built from earlier responses.

```mbt check
///|
fn reify_ref(
  reference : @quickcheck_statemachine.Ref[RefId],
  environment : @quickcheck_statemachine.Environment[RefId],
) -> Result[
  @quickcheck_statemachine.Ref[RefId],
  @quickcheck_statemachine.EnvError,
] {
  match reference {
    Concrete(ref_id) => Ok(Concrete(ref_id))
    Symbolic(fresh_var) =>
      match environment.lookup(fresh_var) {
        Ok(ref_id) => Ok(Concrete(ref_id))
        Err(error) => Err(error)
      }
  }
}

///|
fn reify_command(
  command : Command,
  environment : @quickcheck_statemachine.Environment[RefId],
) -> Result[Command, @quickcheck_statemachine.EnvError] {
  match command {
    Create => Ok(Create)
    Read(reference) =>
      match reify_ref(reference, environment) {
        Ok(concrete) => Ok(Read(concrete))
        Err(error) => Err(error)
      }
    Write(reference, value) =>
      match reify_ref(reference, environment) {
        Ok(concrete) => Ok(Write(concrete, value))
        Err(error) => Err(error)
      }
    Increment(reference) =>
      match reify_ref(reference, environment) {
        Ok(concrete) => Ok(Increment(concrete))
        Err(error) => Err(error)
      }
  }
}
```

After execution, a symbolic `Created` response must be bound to the concrete
reference returned by the system.

```mbt check
///|
fn bind_response(
  symbolic : Response,
  concrete : Response,
  environment : @quickcheck_statemachine.Environment[RefId],
) -> Result[
  @quickcheck_statemachine.Environment[RefId],
  @quickcheck_statemachine.BindError,
] {
  match (symbolic, concrete) {
    (Created(Symbolic(fresh_var)), Created(Concrete(ref_id))) =>
      Ok(environment.insert(fresh_var, ref_id))
    (Created(Symbolic(_)), _) => Err(BindMessage("expected concrete reference"))
    _ => Ok(environment)
  }
}
```

When shrinking removes commands, references may need to be rewritten. Returning
`None` means a candidate command is no longer valid because it depends on a
reference that disappeared.

```mbt check
///|
fn remap_ref(
  reference : @quickcheck_statemachine.Ref[RefId],
  scope : Map[@quickcheck_statemachine.Var, @quickcheck_statemachine.Var],
) -> @quickcheck_statemachine.Ref[RefId]? {
  match reference {
    Concrete(ref_id) => Some(Concrete(ref_id))
    Symbolic(fresh_var) =>
      match scope.get(fresh_var) {
        Some(next_var) => Some(Symbolic(next_var))
        None => None
      }
  }
}

///|
fn remap_command(
  command : Command,
  scope : Map[@quickcheck_statemachine.Var, @quickcheck_statemachine.Var],
) -> Command? {
  match command {
    Create => Some(Create)
    Read(reference) =>
      match remap_ref(reference, scope) {
        Some(next_reference) => Some(Read(next_reference))
        None => None
      }
    Write(reference, value) =>
      match remap_ref(reference, scope) {
        Some(next_reference) => Some(Write(next_reference, value))
        None => None
      }
    Increment(reference) =>
      match remap_ref(reference, scope) {
        Some(next_reference) => Some(Increment(next_reference))
        None => None
      }
  }
}
```

### Assembling The State Machine

All callbacks are packed into a `StateMachine`. The optional `script` parameter
below is just a test convenience: it lets the examples run a fixed command
program.

```mbt check
///|
fn command_name(command : Command) -> String {
  match command {
    Create => "create"
    Read(_) => "read"
    Write(_, _) => "write"
    Increment(_) => "increment"
  }
}

///|
fn config(
  max_commands~ : Int32,
  seed~ : UInt64 = 11,
  cases~ : Int32 = 1,
  shrink~ : Bool = true,
) -> @quickcheck_statemachine.RunConfig {
  {
    seed,
    cases,
    max_commands,
    size: max_commands,
    max_tries: 20,
    shrink,
    max_shrinks: 20,
    max_shrink_rounds: 10,
    required_labels: [],
    required_command_names: [],
  }
}
```

```mbt check
///|
fn sm(
  bug : Bug,
  script~ : Array[Command]? = None,
) -> @quickcheck_statemachine.StateMachine[
  Model,
  Model,
  Command,
  Command,
  Response,
  Response,
  RefId,
  ReferenceSystem,
] {
  let cursor : Array[Int32] = [0]
  @quickcheck_statemachine.StateMachine::new(
    init_symbolic_model=model_empty,
    init_concrete_model=model_empty,
    init_system=() => { refs: [], next_id: 0, },
    generator=(model, size, rng) => {
      match script {
        Some(commands) => {
          ignore(model)
          ignore(size)
          ignore(rng)
          let index = cursor[0]
          if index < commands.length() {
            cursor[0] = index + 1
            Some(commands[index])
          } else {
            None
          }
        }
        None => generator(model, size, rng)
      }
    },
    mock~,
    transition_symbolic=transition,
    transition_concrete=transition,
    precondition~,
    postcondition~,
    response_vars~,
    shrinker~,
    remap_command~,
    reify_command~,
    run_command=(command, system) => semantics(bug, command, system),
    bind_response~,
    command_name~,
  )
}
```

### Running The Property

With the faithful implementation, the command program below passes.

```mbt check
///|
test "sequential property passes without the bug" {
  let reference : @quickcheck_statemachine.Ref[RefId] = Symbolic(@quickcheck_statemachine.Var::{
    id: 0,
  })
  let commands : Array[Command] = [
    Create,
    Write(reference, 4),
    Increment(reference),
    Read(reference),
  ]
  let report = @quickcheck_statemachine.assert_check(
    sm(NoBug, script=Some(commands)),
    config=config(max_commands=commands.length()),
  )
  assert_eq(report.commands_run, 4)
}
```

With the logic bug enabled, the same machinery finds a small counterexample:
create a reference, write `5`, then read it. The implementation returns `6`,
and the model expects `5`.

```mbt check
///|
test "random generation shrinks the logic bug" {
  let result = @quickcheck_statemachine.check(
    sm(LogicBug),
    config=config(seed=37, cases=100, max_commands=8),
  )
  guard result
    is Err(
      PostconditionFailed(
        step_index~,
        response~,
        commands~,
        shrinks~,
        logic~,
        ..
      ),
    ) else {
    fail("expected a shrunk postcondition failure")
  }
  assert_eq(step_index, 2)
  assert_true(response is ReadValue(6))
  assert_eq(commands.length(), 3)
  assert_true(shrinks > 0)
  assert_true(!logic.eval())
}
```

The returned failure carries the minimized symbolic command program, the
concrete invocation/response history, and the failed logical predicate. The
formatting helpers are intentionally small so a test suite can print or save the
parts that are useful for its domain.

```mbt check
///|
test "diagnostics expose commands history and predicate names" {
  let result = @quickcheck_statemachine.check(
    sm(LogicBug),
    config=config(seed=37, cases=100, max_commands=8),
  )
  guard result is Err(PostconditionFailed(commands~, history~, logic~, ..)) else {
    fail("expected a postcondition failure")
  }
  // symbolic commands
  inspect(
    @quickcheck_statemachine.format_commands(commands),
    content=(
      #|0: Create -> Created(Symbolic({ id: 0 }))
      #|1: Write(Symbolic({ id: 0 }), 5) -> Written
      #|2: Read(Symbolic({ id: 0 })) -> ReadValue(5)
      #|
    ),
  )
  // concrete history
  inspect(
    @quickcheck_statemachine.format_history(history),
    content=(
      #|Invocation(pid={ id: 0 }, command=Create)
      #|Response(pid={ id: 0 }, response=Created(Concrete({ id: 0 })))
      #|Invocation(pid={ id: 1 }, command=Write(Concrete({ id: 0 }), 5))
      #|Response(pid={ id: 1 }, response=Written)
      #|Invocation(pid={ id: 2 }, command=Read(Concrete({ id: 0 })))
      #|Response(pid={ id: 2 }, response=ReadValue(6))
      #|
    ),
  )
  // failed predicate
  inspect(
    @quickcheck_statemachine.format_counterexample(logic.counterexample()),
    content="Read",
  )
}
```

## How It Works

A state-machine test has these pieces:

- `Command`: operations that can be generated.
- `Response`: observable results returned by the system.
- `Model`: a pure description of what should be true after each command.
- `precondition`: when a generated command is valid.
- `transition`: how the model changes after a command and response.
- `postcondition`: what must hold after running a command.
- `generator` and `shrinker`: how command programs are generated and minimized.
- `mock`: symbolic responses used during generation and shrinking.
- `reify_command` and `bind_response`: how symbolic references become concrete
  values during execution.
- `run_command`: the real implementation under test.

The sequential property first builds a complete symbolic command program:

1. Start with the initial symbolic model and a fresh symbolic-variable supply.
2. Ask the generator for a command and keep retrying until the precondition
   accepts it, or the retry budget is exhausted.
3. Ask `mock` for the symbolic response and record any variables introduced by
   that response.
4. Advance the symbolic model with the symbolic transition.
5. Repeat until `max_commands` is reached or the generator stops.

The generated program is then replayed against the concrete system:

1. Start with the initial concrete model, initial system, empty environment, and
   empty history.
2. Reify symbolic references into concrete references using the environment.
3. Execute the command against the system and record invocation/response
   history.
4. Check the postcondition against the pre-state model and observed response.
5. Bind any new concrete references returned by the response.
6. Advance the concrete model, check the invariant, and collect labels.
7. After the program finishes, run cleanup and coverage checks.

When `check` finds a semantic failure and `shrink` is enabled, it shrinks the
generated command program and reports a smaller counterexample. Direct
`run_commands` and `replay` calls execute the supplied program as-is.

## More Examples

The repository contains smaller focused examples:

- [counter](counter_test.mbt) shows the smallest counter-style state machine.
- [queue](queue_test.mbt) checks a mutable circular queue against a pure FIFO model.
- [filesystem](filesystem_test.mbt) shows symbolic handles and label coverage diagnostics.
- [jug](jug_test.mbt) uses a state machine as a search problem for the water-jug
  puzzle.

Replay is exposed through `replay`, `assert_replay`, and `run_saved_commands`;
the examples in this README use scripted generation with `assert_check`.

This MoonBit package currently exposes `generate_parallel_commands`,
`ParallelCommands`, and `run_parallel_commands`. The current runner
deterministically linearises commands as `prefix`, then `left`, then `right`.
The root package is not a concurrent linearizability checker.

Async parallel checking is available from the native-only
`moonbit-community/quickcheck_statemachine/async_parallel` package. It provides
`AsyncStateMachine`, `AsyncStateMachine::from_sync`,
`run_parallel_commands_async`, `check_parallel_async`, and
`assert_check_parallel_async`.

`AsyncStateMachine` mirrors `StateMachine`: pure model, generation, reification,
binding, shrinking, naming, and labelling callbacks keep the same shape.
`init_system`, `run_command`, and `cleanup` are async. `from_sync` supports
reuse of an existing synchronous spec. Commands without an async suspension point
still behave atomically under MoonBit's cooperative async runtime.

`run_parallel_commands_async` executes the `prefix` sequentially, runs `left` and
`right` as async tasks, records the concrete invocation/response history, and
searches for a sequential linearization that respects real-time order. Async-only
failures use `AsyncRunFailure`: a linearizability bug is reported as
`LinearizationFailed`, branch environment conflicts are reported as
`BranchEnvironmentMergeFailed`, and replay/config/generation failures wrap the
existing synchronous `RunFailure` inside `ReplayFailed`.

Async failures keep the original `ParallelCommands` as the canonical
counterexample. The flattened `Commands` value exists for reports, coverage, and
compatibility with existing formatting helpers. The first async implementation
does not shrink parallel failures. `shrinks` and `shrink_rounds` are `0`.
Manual parallel chunks with more than six branch operations fail before system
initialization with `LinearizationBudgetExceeded`. This bounds the DFS
linearization search.
