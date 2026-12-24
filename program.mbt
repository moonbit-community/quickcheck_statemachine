///|
/// A generated command and the response predicted by `mock`. The shrinker uses
/// `vars` to match the variables in this response to their replacements.
#derive(Eq, Debug)
pub(all) struct Command[CSym, RSym] {
  command : CSym
  response : RSym
  vars : Array[Var]
}

///|
pub extend Command with Eq::{not_equal, equal}

///|
pub extend Command with Debug::{to_repr}

///|
/// A sequence of symbolic commands and predicted responses. Save this sequence
/// to replay a test with a fresh system.
#derive(Eq, Debug)
pub(all) struct Commands[CSym, RSym] {
  commands : Array[Command[CSym, RSym]]
}

///|
pub extend Commands with Eq::{not_equal, equal}

///|
pub extend Commands with Debug::{to_repr}

///|
/// Constructs an empty command program.
pub fn[CSym, RSym] Commands::empty() -> Commands[CSym, RSym] {
  { commands: [], }
}

///|
/// Returns the number of generated commands.
pub fn[CSym, RSym] Commands::length(self : Commands[CSym, RSym]) -> Int32 {
  self.commands.length()
}

///|
/// Appends one command while preserving the original program.
pub fn[CSym, RSym] Commands::append(
  self : Commands[CSym, RSym],
  command : Command[CSym, RSym],
) -> Commands[CSym, RSym] {
  let commands = self.commands.copy()
  commands.push(command)
  { commands, }
}

///|
/// Concatenates two command programs.
pub fn[CSym, RSym] Commands::concat(
  left : Commands[CSym, RSym],
  right : Commands[CSym, RSym],
) -> Commands[CSym, RSym] {
  let commands = left.commands.copy()
  for command in right.commands {
    commands.push(command)
  }
  { commands, }
}

///|
/// Settings for generating, checking and shrinking test cases.
#derive(Eq, Debug)
pub(all) struct RunConfig {
  // Base seed. `check` derives case seeds by adding the case index.
  seed : UInt64
  // Number of independent generated programs to test.
  cases : Int32
  // Maximum length of each generated command program.
  max_commands : Int32
  // Size hint passed to the user generator.
  size : Int32
  // Maximum number of generator calls per command, including the first attempt.
  max_tries : Int32
  // Whether `check` should minimize a failing generated program.
  shrink : Bool
  // Maximum number of accepted shrink steps.
  max_shrinks : Int32
  // Maximum rounds of searching for a smaller failing program.
  max_shrink_rounds : Int32
  // Labels that each case must cover.
  required_labels : Array[String]
  // Command names that each case must cover.
  required_command_names : Array[String]
}

///|
pub extend RunConfig with Eq::{not_equal, equal}

///|
pub extend RunConfig with Debug::{to_repr}

///|
/// Runs 100 cases of up to 50 commands each, with shrinking enabled.
pub fn RunConfig::default() -> RunConfig {
  {
    seed: 37,
    cases: 100,
    max_commands: 50,
    size: 100,
    max_tries: 100,
    shrink: true,
    max_shrinks: 100,
    max_shrink_rounds: 20,
    required_labels: [],
    required_command_names: [],
  }
}

///|
/// `Default` implementation forwarding to `RunConfig::default`.
pub impl Default for RunConfig with fn default() {
  RunConfig::default()
}

///|
/// Failures that can occur while generating a symbolic command program.
#derive(Eq, Debug)
pub(all) enum GenerationFailure[MSym, CSym, RSym] {
  // A configuration value is outside its allowed range.
  InvalidGenerationConfig(String)
  // The precondition rejected every attempt at this step. Return `None` from
  // the generator when the model reaches a terminal state.
  Deadlock(
    step_index~ : Int32,
    model~ : MSym,
    commands~ : Commands[CSym, RSym],
    last_precondition~ : Logic?,
  )
}

///|
pub extend GenerationFailure with Eq::{not_equal, equal}

///|
pub extend GenerationFailure with Debug::{to_repr}

///|
/// Describes how to generate commands and check their effects. Generation and
/// shrinking use the symbolic model. Replay resolves references and checks the
/// system against the concrete model. Each stage can use its own model, command
/// and response types.
pub struct StateMachine[MSym, MCon, CSym, CCon, RSym, RCon, V, S] {
  // Initial model used by generation and shrinking.
  init_symbolic_model : () -> MSym
  // Initial model used by replay against the concrete system.
  init_concrete_model : () -> MCon
  // Creates the mutable system under test for one replay.
  init_system : () -> S raise
  // Proposes a command for the current model. Return `None` to end the program.
  generator : (MSym, Int32, @splitmix.RandomState) -> CSym?
  // Predicts a response. Allocate a fresh `Var` for each new resource.
  mock : (MSym, CSym, GenSym) -> (RSym, GenSym)
  // Extracts variables introduced by a symbolic response, in positional order.
  response_vars : (RSym) -> Array[Var]
  // Advances the symbolic model during generation and shrink validation.
  transition_symbolic : (MSym, CSym, RSym) -> MSym
  // Advances the concrete model after executing a concrete command.
  transition_concrete : (MCon, CCon, RCon) -> MCon
  // Checks whether the symbolic model allows this command.
  precondition : (MSym, CSym) -> Logic
  // Checks the response against the model from before the command.
  postcondition : (MCon, CCon, RCon) -> Logic
  // Checks model-wide properties after each transition.
  invariant : (MCon) -> Logic
  // Produces smaller versions of one symbolic command.
  shrinker : (MSym, CSym) -> Array[CSym]
  // Rewrites references after a shrink. Return `None` for a missing dependency.
  remap_command : (CSym, Map[Var, Var]) -> CSym?
  // Turns symbolic references into concrete values using the environment.
  reify_command : (CSym, Environment[V]) -> Result[CCon, EnvError]
  // Executes the concrete command against the mutable system under test.
  run_command : (CCon, S) -> RCon raise
  // Matches variables from the predicted response to actual return values.
  bind_response : (RSym, RCon, Environment[V]) -> Result[
    Environment[V],
    BindError,
  ]
  // Releases resources after replay, including on failure.
  cleanup : (MCon, S) -> Unit raise
  // Human-readable command family name used for coverage reports.
  command_name : (CSym) -> String
  // Semantic labels collected from concrete execution for coverage reports.
  label : (MCon, CCon, RCon) -> Array[String]
}

///|
/// Builds a state machine. By default all conditions pass, commands keep their
/// original references and share the name "command", and cleanup does nothing.
/// Supply `response_vars` and `remap_command` to track dependencies during
/// shrinking.
pub fn[MSym, MCon, CSym, CCon, RSym, RCon, V, S] StateMachine::new(
  init_symbolic_model~ : () -> MSym,
  init_concrete_model~ : () -> MCon,
  init_system~ : () -> S raise,
  generator~ : (MSym, Int32, @splitmix.RandomState) -> CSym?,
  mock~ : (MSym, CSym, GenSym) -> (RSym, GenSym),
  transition_symbolic~ : (MSym, CSym, RSym) -> MSym,
  transition_concrete~ : (MCon, CCon, RCon) -> MCon,
  reify_command~ : (CSym, Environment[V]) -> Result[CCon, EnvError],
  run_command~ : (CCon, S) -> RCon raise,
  bind_response~ : (RSym, RCon, Environment[V]) -> Result[
    Environment[V],
    BindError,
  ],
  postcondition~ : (MCon, CCon, RCon) -> Logic = (_, _, _) => Logic::top(),
  precondition~ : (MSym, CSym) -> Logic = (_, _) => Logic::top(),
  invariant~ : (MCon) -> Logic = _ => Logic::top(),
  response_vars~ : (RSym) -> Array[Var] = _ => [],
  shrinker~ : (MSym, CSym) -> Array[CSym] = (_, _) => [],
  remap_command~ : (CSym, Map[Var, Var]) -> CSym? = (command, _) => {
    Some(command)
  },
  cleanup~ : (MCon, S) -> Unit raise = (_, _) => (),
  command_name~ : (CSym) -> String = _ => "command",
  label~ : (MCon, CCon, RCon) -> Array[String] = (_, _, _) => [],
) -> StateMachine[MSym, MCon, CSym, CCon, RSym, RCon, V, S] {
  {
    init_symbolic_model,
    init_concrete_model,
    init_system,
    generator,
    mock,
    response_vars,
    transition_symbolic,
    transition_concrete,
    precondition,
    postcondition,
    invariant,
    shrinker,
    remap_command,
    reify_command,
    run_command,
    bind_response,
    cleanup,
    command_name,
    label,
  }
}

///|
// Generation and replay share these limits.
fn validate_generation_config(config : RunConfig) -> String? {
  if config.cases < 0 {
    Some("cases must be non-negative")
  } else if config.max_commands < 0 {
    Some("max_commands must be non-negative")
  } else if config.size < 0 {
    Some("size must be non-negative")
  } else if config.max_tries <= 0 {
    Some("max_tries must be positive")
  } else if config.max_shrinks < 0 {
    Some("max_shrinks must be non-negative")
  } else if config.max_shrink_rounds < 0 {
    Some("max_shrink_rounds must be non-negative")
  } else {
    None
  }
}

///|
// Outcome of selecting a command for one step.
priv enum Selection[CSym] {
  // The generator explicitly stopped this program.
  Stop
  // A command satisfied the precondition.
  Selected(CSym)
  // Keep the last rejected condition to explain the deadlock.
  Exhausted(Logic?)
}

///|
// Try up to `max_tries` proposals. A generator result of `None` ends the
// program immediately.
fn[MSym, MCon, CSym, CCon, RSym, RCon, V, S] select_symbolic_command(
  spec : StateMachine[MSym, MCon, CSym, CCon, RSym, RCon, V, S],
  model : MSym,
  size : Int32,
  rng : @splitmix.RandomState,
  max_tries : Int32,
) -> Selection[CSym] {
  for tries = 0, last_precondition = None; tries < max_tries; {
    match (spec.generator)(model, size, rng) {
      None => break Stop
      Some(command) => {
        let precondition = (spec.precondition)(model, command)
        if precondition.eval() {
          break Selected(command)
        } else {
          continue tries + 1, Some(precondition)
        }
      }
    }
  } nobreak {
    Exhausted(last_precondition)
  }
}

///|
/// Generates up to `max_commands` commands from the supplied seed. Each
/// accepted command advances the model using its predicted response. Returns
/// `Deadlock` if the precondition rejects every attempt at a step.
pub fn[MSym, MCon, CSym, CCon, RSym, RCon, V, S] generate_commands_with_seed(
  spec : StateMachine[MSym, MCon, CSym, CCon, RSym, RCon, V, S],
  config~ : RunConfig = RunConfig::default(),
  seed~ : UInt64 = config.seed,
) -> Result[Commands[CSym, RSym], GenerationFailure[MSym, CSym, RSym]] {
  match validate_generation_config(config) {
    Some(message) => Err(InvalidGenerationConfig(message))
    None => {
      let rng = @splitmix.RandomState(seed~)
      let initial_commands : Commands[CSym, RSym] = Commands::empty()
      for step_index = 0, model = (spec.init_symbolic_model)(), gen_sym = GenSym::new(), commands = initial_commands; step_index <
         config.max_commands; {
        match
          select_symbolic_command(
            spec,
            model,
            config.size,
            rng,
            config.max_tries,
          ) {
          Stop => break Ok(commands)
          Exhausted(last_precondition) =>
            break Err(
              Deadlock(step_index~, model~, commands~, last_precondition~),
            )
          Selected(symbolic_command) => {
            // Later commands can refer to variables introduced by this
            // response.
            let (symbolic_response, next_gen_sym) = (spec.mock)(
              model, symbolic_command, gen_sym,
            )
            let vars = (spec.response_vars)(symbolic_response)
            let command = Command::{
              command: symbolic_command,
              response: symbolic_response,
              vars,
            }
            let next_model = (spec.transition_symbolic)(
              model,
              command.command,
              command.response,
            )
            continue step_index + 1,
              next_model,
              next_gen_sym,
              commands.append(command)
          }
        }
      } nobreak {
        Ok(commands)
      }
    }
  }
}

///|
/// Generates one symbolic command program using `config.seed`.
pub fn[MSym, MCon, CSym, CCon, RSym, RCon, V, S] generate_commands(
  spec : StateMachine[MSym, MCon, CSym, CCon, RSym, RCon, V, S],
  config~ : RunConfig = RunConfig::default(),
) -> Result[Commands[CSym, RSym], GenerationFailure[MSym, CSym, RSym]] {
  generate_commands_with_seed(spec, config~)
}
