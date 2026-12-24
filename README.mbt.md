# moonbit-community/quickcheck_statemachine

A queue can pass a test for every individual operation and still report the
wrong size when its write index wraps around. With `quickcheck_statemachine`,
you describe the expected behavior in a MoonBit model. The library generates
sequences of operations, checks the system's responses against the model and
tries to shorten a failing sequence.

For a small working example, see the [counter test](counter_test.mbt).
The walkthrough below shows how to test operations that depend on values
returned by earlier calls.

## Testing mutable references

Suppose you create a reference, write `5` and read it back. The read should
return `5`. We'll introduce a bug that makes it return `6` and see how the
library finds those three steps in a longer program.

### Commands and responses

A program can create, read, write or increment a reference. The generator
needs a way to say "read the reference from step 0" before the system has
assigned it an ID. We use `Ref[RefId]` for both the symbolic name in the
generated program and the concrete ID used at runtime.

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

When `Create` returns `Created`, the runner records the ID under the symbolic
name. Later commands can look up that ID in the execution environment.

### The system under test

Each entry in the array holds an ID and its current value. The `Bug` parameter
lets us run the same tests against two versions of the write operation.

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

These helpers extract a concrete ID, find its value and update the array.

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

`semantics` runs a command on the system. With `LogicBug` enabled, writing
any value from `5` through `10` stores one more than the caller supplied.
Both versions acknowledge the write with `Written`, so we need a later read
to see the difference.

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

### The model

The model tracks the value each reference should hold. It starts empty.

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

`model_update` copies the entries before changing them. That keeps the old
state available for checking the response.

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

### Which commands are valid?

`Create` is always valid. Every other command needs a reference that the
model already knows about.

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

### How commands change the model

`transition` sets a new reference to zero, stores the requested value on a
write and adds one on an increment. We use the same rules during generation
and replay.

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

### Checking responses

`postcondition` receives the model from just before the call. For a read,
compare the returned value with that model. For creation, check that the
transition gives the new reference an initial value of zero.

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

### Generating and shrinking commands

Start with `Create`. Once the model has a reference, choose among all four
operations. Writes use values from 0 through 15, including both boundaries
of the buggy range.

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

The library tries deleting commands, then asks `shrinker` for simpler
versions of individual commands. Here a write can try zero or half its value.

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

### Predicting responses

`mock` gives the generator a response to use when advancing the model.
Only `Create` introduces a variable. `response_vars` lists it so the
shrinker can track which commands depend on it.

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

### Resolving references during replay

Before each call, `reify_command` looks up the concrete ID for each symbolic
reference. A missing binding produces an `EnvError`.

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

After a successful `Create`, `bind_response` pairs the variable from `mock`
with the ID that the system returned.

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

### Keeping references valid during shrinking

Deleting a `Create` can change the names of later references. `scope` maps
each surviving name to its new variable. Return `None` if a command needs
a deleted reference so the shrinker can discard that candidate.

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

### Building the state machine

Give each operation a name for the coverage report. The examples use a
short run configuration so we can inspect individual cases.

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

`sm` connects the callbacks to `StateMachine::new`. Pass `script` to run a
fixed sequence or omit it to generate random commands.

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

### Running the property

First, write `4`, increment it and read it back. `assert_check` fails the
test if any step disagrees with the model.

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

Now enable `LogicBug` and use `check` to inspect the failure. With seed 37,
the shrinker finds a three-command example. The read at index 2 returns `6`
where the model expects `5`.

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

### Reading a failure

Compare the last lines of `format_commands` and `format_history` below.
The first shows the predicted read, the second shows the actual response.
`format_counterexample` identifies the predicate that failed.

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

## Running your own tests

- Use `check` to generate cases or `assert_check` to fail a test on the
  first error. Case seeds start at `config.seed` and increase by one.
- Use `run_commands`, `replay` or `assert_replay` for a fixed program.
  These run the supplied commands as written. To store a regression case,
  encode the symbolic commands with `save_commands` and pass your decoder
  to `run_saved_commands`.
- Use `generate_parallel_commands` to split a generated sequence into
  `ParallelCommands`. The synchronous `run_parallel_commands` runs
  `prefix`, `left` and `right` in that order. For overlapping calls and
  linearizability checks, see the native [async runner](async_parallel/README.mbt.md).

### Generation and replay

Generation starts with the symbolic model. For each step, the generator can
return `None` to finish or propose a command. If `precondition` rejects
`max_tries` proposals at one step, generation reports `Deadlock`. Each
accepted command advances the model using its `mock` response until the
program reaches `max_commands` or the generator stops.

Replay starts with a fresh system, concrete model and empty environment.
The runner resolves references, records each invocation and response, checks
the postcondition and binds new values. It checks `invariant` on the next
state and collects labels. After cleanup, it checks `required_labels` and
`required_command_names` for that case.

With `shrink` enabled, `check` tries shorter programs after a replay error.
It validates dependencies and preconditions before rerunning each candidate.
Coverage failures keep the full sequence so you can see which scenarios ran.

## More examples

- [Queue](queue_test.mbt) compares a circular buffer with a FIFO array.
- [Deque](deque_test.mbt) checks indexing, iterators, views and capacity.
- [File system](filesystem_test.mbt) tracks open handles and uses labels to
  check that tests reach error cases.
- [Water jugs](jug_test.mbt) turns a puzzle solution into a counterexample.
