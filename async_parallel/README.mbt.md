# async_parallel

Use `moonbit-community/quickcheck_statemachine/async_parallel` to check
whether overlapping calls on a shared system behave like some valid sequence
of calls. This property is called *linearizability*. It can catch races in
async queues, caches and other shared resources.

The package targets native MoonBit. Run its tests with `moon test --target native`.

## A counter with two overlapping calls

Start at zero. The left branch increments the counter while the right branch
reads it. If the calls overlap, the read can return either 0 or 1. If the
increment finishes before the read starts, only 1 is valid.

The example uses an empty setup sequence and calls `@async.pause()` in each
operation to give the other branch a chance to run.

```mbt check
///|
#derive(Eq, Debug)
enum DemoCommand {
  DemoIncr
  DemoGet
}

///|
#derive(Eq, Debug)
enum DemoResponse {
  DemoUnit
  DemoValue(Int32)
}

///|
struct DemoSystem {
  mut value : Int32
}

///|
fn demo_expected(model : Int32, command : DemoCommand) -> DemoResponse {
  match command {
    DemoIncr => DemoUnit
    DemoGet => DemoValue(model)
  }
}

///|
fn demo_transition(
  model : Int32,
  command : DemoCommand,
  response : DemoResponse,
) -> Int32 {
  ignore(response)
  match command {
    DemoIncr => model + 1
    DemoGet => model
  }
}

///|
fn demo_command(
  command : DemoCommand,
  response : DemoResponse,
) -> @qsm.Command[DemoCommand, DemoResponse] {
  @qsm.Command::{ command, response, vars: [], }
}

///|
fn demo_spec() -> @async_parallel.AsyncStateMachine[
  Int32,
  Int32,
  DemoCommand,
  DemoCommand,
  DemoResponse,
  DemoResponse,
  Unit,
  DemoSystem,
] {
  @async_parallel.AsyncStateMachine::new(
    init_symbolic_model=() => 0,
    init_concrete_model=() => 0,
    init_system=() => { value: 0, },
    generator=(_, _, _) => None,
    mock=(model, command, gen_sym) => (demo_expected(model, command), gen_sym),
    transition_symbolic=demo_transition,
    transition_concrete=demo_transition,
    reify_command=(command, _) => Ok(command),
    run_command=(command, system) => {
      match command {
        DemoIncr => {
          @async.pause()
          system.value += 1
          DemoUnit
        }
        DemoGet => {
          @async.pause()
          DemoValue(system.value)
        }
      }
    },
    bind_response=(_, _, environment) => Ok(environment),
    postcondition=(model, command, response) => {
      @qsm.Logic::predicate(
        name="response matches the model",
        value=response == demo_expected(model, command),
      )
    },
    command_name=command => {
      match command {
        DemoIncr => "incr"
        DemoGet => "get"
      }
    },
  )
}

///|
async test "README async parallel smoke test" {
  let commands = @qsm.ParallelCommands::{
    prefix: @qsm.Commands::empty(),
    left: @qsm.Commands::{ commands: [demo_command(DemoIncr, DemoUnit)], },
    right: @qsm.Commands::{ commands: [demo_command(DemoGet, DemoValue(0))], },
  }
  match
    @async_parallel.run_parallel_commands_async(demo_spec(), commands, config={
      seed: 1,
      cases: 1,
      max_commands: 4,
      size: 4,
      max_tries: 10,
      shrink: false,
      max_shrinks: 0,
      max_shrink_rounds: 0,
      required_labels: [],
      required_command_names: [],
    }) {
    Ok(report) => assert_eq(report.commands_run, 2)
    Err(failure) =>
      fail("unexpected async parallel failure: \{@debug.to_string(failure)}")
  }
}
```

## Choosing a runner

| Function | When to use it |
| --- | --- |
| `run_parallel_commands_async(spec, commands, config?)` | Run one hand-written or saved `ParallelCommands` case. |
| `check_parallel_async(spec, config?)` | Generate up to `config.cases` cases and inspect the first failure. |
| `assert_check_parallel_async(spec, config?)` | Return the report or fail the test with the failure's debug representation. |

Call these functions from an `async fn` or `async test`. The assertion helper
requires `Debug` for the model, command and response types.

To reuse a synchronous model, call `AsyncStateMachine::from_sync(spec)`.
MoonBit schedules tasks cooperatively, so a synchronous command runs as
one atomic step. To exercise a race within a command, use `AsyncStateMachine::new`
and let `run_command` yield at the point of interest through async I/O or
`@async.pause()`.

## Defining the state machine

`AsyncStateMachine[MSym, MCon, CSym, CCon, RSym, RCon, V, S]` uses the same
type parameters as the root package's `StateMachine`.

| Role | Generation | Execution |
| --- | --- | --- |
| Model | `MSym` | `MCon` |
| Command | `CSym` | `CCon` |
| Response | `RSym` | `RCon` |

The counter uses the same types in both stages. A file system might use
a symbolic variable during generation and a file handle during execution.
`V` is the type of the value bound to a variable. `S` is the system shared
by both branches in one case.

### Required callbacks

- Start generation with `init_symbolic_model`. Given the model, size and
  random state, `generator` proposes a command or returns `None` to finish.
  `mock` predicts its response and `transition_symbolic` advances the model.
- Create the system with `init_system` and start the model with
  `init_concrete_model`. For each call, `reify_command` resolves variables
  through `Environment[V]`, `run_command` acts on the system and
  `bind_response` records the returned values.
- Use `transition_concrete` to compute the next model from the current state,
  command and observed response. The search can try several orders for the
  same calls, so each transition must leave the previous model intact.

Only `init_system`, `run_command` and the optional `cleanup` are async.
Keep the model and its checks deterministic.

### Optional callbacks

`precondition` decides which commands generation accepts. `postcondition`
checks a response against the state before the call. `invariant` checks
the state after the transition. All three default to true.

By default, `command_name` returns `"command"`, `label`, `response_vars` and
`shrinker` return empty arrays, `remap_command` keeps the original command,
and `cleanup` does nothing. The async runner keeps the original failing
program, with `shrinks` and `shrink_rounds` both set to zero.

## How the runner splits a program

The root package defines `ParallelCommands` with three fields.

```text
prefix : Commands[CSym, RSym]
left   : Commands[CSym, RSym]
right  : Commands[CSym, RSym]
```

The runner executes `prefix` in order, then runs `left` and `right` as
separate tasks on the same system. Each task runs its own commands in order.
Replaying a program preserves the branches. Scheduling can vary between runs.

For generated cases, `config.max_commands` limits the initial sequential
program. The first half becomes the prefix. The generator then takes up to
six consecutive commands and splits them evenly between branches, giving
the right branch any extra command.

Each addition must pass two checks. First, `remap_command` must accept every
command using just the variables from the prefix. Second, in every permutation,
each command must satisfy its precondition and `mock` must introduce the
recorded number of variables. At the first rejected addition the generator
stops and drops the remaining commands.

## Sharing references

For a command that creates a resource, allocate a variable with `GenSym::fresh`
in `mock`. List new variables in the same order in `response_vars` and bind
each to its actual value in `bind_response`. Implement `remap_command` to
return `None` when a referenced variable is missing from the supplied scope.

Put a resource in the prefix if both branches need it. Each branch starts
with a copy of the prefix environment and sees its own new bindings. A lookup
that depends on the other branch's new variable can fail with
`ReplayFailed(... ReifyFailed ...)`.

After both branches finish, the runner merges only bindings for variables
absent from the prefix. If both branches introduce the same variable, the
merge returns `BranchEnvironmentMergeFailed`. Use fresh names in
`bind_response` because the merge skips updates to prefix variables.

## Reading the history

The runner numbers calls from zero in prefix, left, right order. Use the
`Pid` to pair an `Invocation` with its `Response` or `Exception`. The order
of events in `history` tells you which calls actually overlapped.

For each possible sequential order, the checker preserves real-time order.
A call that finished before another began comes first. Overlapping calls
can go in either order. The checker tests each response against the model,
advances the model and checks the invariant. It stops at the first complete
order that passes.

## Diagnosing failures

| `AsyncRunFailure` variant | What to inspect |
| --- | --- |
| `LinearizationFailed` | Compare `history` with `logic` to see why every allowed order failed. |
| `LinearizationBudgetExceeded` | Count `left` and `right` together. The runner rejects more than six calls before `init_system` because the number of possible orders grows factorially. |
| `BranchEnvironmentMergeFailed` | Look for a variable introduced by both branches. |
| `ReplayFailed` | Inspect the wrapped `RunFailure` for configuration, generation, execution, cleanup or coverage errors. |

Save `parallel_commands` to reproduce the branch layout. It can be `None`
for configuration or generation errors. A successful run that raises during
cleanup reports `CleanupFailed`. If execution already failed, that error
takes precedence. After successful cleanup, missing `required_labels` or
`required_command_names` produce `CoverageFailed`.

Generated cases use `config.seed + case_index`. In a successful `RunReport`,
`cases_run` and `commands_run` cover the whole run. The flattened commands,
history, labels and command distribution describe the last case.
