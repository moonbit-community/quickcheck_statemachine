// ref: https://stevana.github.io/the_sad_state_of_property-based_testing_libraries.html

///|
// An integer models the counter. Each increment adds one, and each read checks
// the running total.
fn case_config(
  max_commands~ : Int32,
  cases~ : Int32 = 1,
  max_tries~ : Int32 = 10,
  shrink~ : Bool = true,
  max_shrinks~ : Int32 = 100,
  max_shrink_rounds~ : Int32 = 20,
  required_labels~ : Array[String] = [],
  required_command_names~ : Array[String] = [],
) -> @quickcheck_statemachine.RunConfig {
  {
    seed: 20240702,
    cases,
    max_commands,
    size: max_commands,
    max_tries,
    shrink,
    max_shrinks,
    max_shrink_rounds,
    required_labels,
    required_command_names,
  }
}

///|
#derive(Eq, Debug)
enum CounterCommand {
  CounterIncr
  CounterGet
}

///|
#derive(Eq, Debug)
enum CounterResponse {
  CounterIncrDone
  CounterGot(Int32)
}

///|
#derive(Eq, Debug)
struct CounterSystem {
  mut value : Int32
}

///|
fn run_counter_command(
  command : CounterCommand,
  system : CounterSystem,
) -> CounterResponse {
  match command {
    CounterIncr => {
      system.value += 1
      CounterIncrDone
    }
    CounterGet => CounterGot(system.value)
  }
}

///|
fn run_counter_with_42_bug(
  command : CounterCommand,
  system : CounterSystem,
) -> CounterResponse {
  match command {
    CounterIncr => {
      if system.value != 42 {
        system.value += 1
      }
      CounterIncrDone
    }
    CounterGet => CounterGot(system.value)
  }
}

///|
fn counter_transition(model : Int32, command : CounterCommand) -> Int32 {
  match command {
    CounterIncr => model + 1
    CounterGet => model
  }
}

///|
fn counter_expected(model : Int32, command : CounterCommand) -> CounterResponse {
  match command {
    CounterIncr => CounterIncrDone
    CounterGet => CounterGot(model)
  }
}

///|
fn counter_name(command : CounterCommand) -> String {
  match command {
    CounterIncr => "incr"
    CounterGet => "get"
  }
}

///|
fn counter_generator(
  model : Int32,
  size : Int32,
  rng : @splitmix.RandomState,
) -> CounterCommand? {
  ignore(model)
  ignore(size)
  if rng.next_positive_int() % 2 == 0 {
    Some(CounterIncr)
  } else {
    Some(CounterGet)
  }
}

///|
fn counter_base_spec(
  generator : (Int32, Int32, @splitmix.RandomState) -> CounterCommand?,
  run_command~ : (CounterCommand, CounterSystem) -> CounterResponse = run_counter_command,
) -> @quickcheck_statemachine.StateMachine[
  Int32,
  Int32,
  CounterCommand,
  CounterCommand,
  CounterResponse,
  CounterResponse,
  Unit,
  CounterSystem,
] {
  @quickcheck_statemachine.StateMachine::new(
    init_symbolic_model=() => 0,
    init_concrete_model=() => 0,
    init_system=() => { value: 0, },
    generator~,
    mock=(model, command, gen_sym) => {
      (counter_expected(model, command), gen_sym)
    },
    transition_symbolic=(model, command, response) => {
      ignore(response)
      counter_transition(model, command)
    },
    transition_concrete=(model, command, response) => {
      ignore(response)
      counter_transition(model, command)
    },
    reify_command=(command, environment) => {
      ignore(environment)
      Ok(command)
    },
    run_command=(command, system) => run_command(command, system),
    bind_response=(symbolic, concrete, environment) => {
      ignore(symbolic)
      ignore(concrete)
      Ok(environment)
    },
    postcondition=(model, command, response) => {
      @quickcheck_statemachine.Logic::predicate(
        name="counter response matches model",
        value=response == counter_expected(model, command),
      )
    },
    command_name=counter_name,
  )
}

///|
fn counter_script_spec(
  commands : Array[CounterCommand],
  run_command~ : (CounterCommand, CounterSystem) -> CounterResponse = run_counter_command,
) -> @quickcheck_statemachine.StateMachine[
  Int32,
  Int32,
  CounterCommand,
  CounterCommand,
  CounterResponse,
  CounterResponse,
  Unit,
  CounterSystem,
] {
  let cursor : Array[Int32] = [0]
  counter_base_spec(
    (model, size, rng) => {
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
    },
    run_command~,
  )
}

///|
fn counter_random_spec(
  run_command~ : (CounterCommand, CounterSystem) -> CounterResponse = run_counter_command,
) -> @quickcheck_statemachine.StateMachine[
  Int32,
  Int32,
  CounterCommand,
  CounterCommand,
  CounterResponse,
  CounterResponse,
  Unit,
  CounterSystem,
] {
  counter_base_spec(counter_generator, run_command~)
}

///|
fn counter_increments_then_get(count : Int32) -> Array[CounterCommand] {
  let commands : Array[CounterCommand] = []
  for _ in 0..<count {
    commands.push(CounterIncr)
  }
  commands.push(CounterGet)
  commands
}

///|
// Read between increments to check intermediate values.
test "counter passes against faithful implementation" {
  let commands : Array[CounterCommand] = [
    CounterIncr,
    CounterGet,
    CounterIncr,
    CounterGet,
  ]
  let summary = @quickcheck_statemachine.assert_check(
    counter_script_spec(commands),
    config=case_config(max_commands=commands.length()),
  )
  inspect(summary.cases_run, content="1")
  inspect(summary.commands_run, content="4")
  inspect(
    @debug.to_string(summary.command_distribution),
    content="[(\"incr\", 2), (\"get\", 2)]",
  )
  inspect(
    @quickcheck_statemachine.format_commands(summary.commands),
    content=(
      #|0: CounterIncr -> CounterIncrDone
      #|1: CounterGet -> CounterGot(1)
      #|2: CounterIncr -> CounterIncrDone
      #|3: CounterGet -> CounterGot(2)
      #|
    ),
  )
}

///|
// Check randomly generated sequences against the integer model.
test "counter random generation passes against faithful implementation" {
  let summary = @quickcheck_statemachine.assert_check(
    counter_random_spec(),
    config=case_config(cases=100, max_commands=50, required_command_names=[
      "incr", "get",
    ]),
  )
  inspect(summary.cases_run, content="100")
  inspect(summary.commands_run, content="5000")
}

///|
// The counter sticks at 42. The next increment takes the model to 43, and the
// read exposes the difference.
test "counter catches value 42 increment bug" {
  let commands = counter_increments_then_get(43)
  let result = @quickcheck_statemachine.check(
    counter_script_spec(commands, run_command=run_counter_with_42_bug),
    config=case_config(max_commands=commands.length()),
  )
  guard result
    is Err(
      PostconditionFailed(
        step_index~,
        command~,
        response~,
        model~,
        next_model~,
        commands~,
        logic~,
        ..
      ),
    ) else {
    fail("expected counter postcondition failure")
  }
  inspect(
    "\{step_index}: \{@debug.to_string(command)} -> \{@debug.to_string(response)}, model=\{model}, next=\{next_model}",
    content="43: CounterGet -> CounterGot(42), model=43, next=43",
  )
  inspect(commands.length(), content="44")
  inspect(
    @quickcheck_statemachine.format_counterexample(logic.counterexample()),
    content="counter response matches model",
  )
}

///|
// This seed reaches 43. Shrinking removes the reads that precede the first
// mismatch.
test "counter random generation shrinks value 42 increment bug" {
  let result = @quickcheck_statemachine.check(
    counter_random_spec(run_command=run_counter_with_42_bug),
    config=case_config(cases=100, max_commands=96, max_shrink_rounds=100),
  )
  guard result
    is Err(
      PostconditionFailed(
        step_index~,
        command~,
        response~,
        commands~,
        shrinks~,
        ..
      ),
    ) else {
    fail("expected generated counter postcondition failure")
  }
  assert_true(command is CounterGet)
  assert_true(response is CounterGot(42))
  assert_eq(step_index, 43)
  assert_eq(commands.length(), 44)
  assert_true(shrinks > 0)
}
