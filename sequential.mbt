///|
/// Results of a successful run. Counts cover all cases. The program, history,
/// labels and command distribution describe the last case.
#derive(Eq, Debug)
pub(all) struct RunReport[CSym, RSym, CCon, RCon] {
  // Seed used for the first generated case.
  seed : UInt64
  // Number of cases completed by `check`, or 1 for direct replay.
  cases_run : Int32
  // Total number of concrete commands executed.
  commands_run : Int32
  // Last generated or replayed symbolic program.
  commands : Commands[CSym, RSym]
  // Concrete invocation/response trace from the last replay.
  history : History[CCon, RCon]
  // Distinct labels from the last case.
  labels : Array[String]
  // Command-name counts for the symbolic program.
  command_distribution : Array[(String, Int32)]
  // Number of accepted shrink steps.
  shrinks : Int32
  // Number of shrink rounds.
  shrink_rounds : Int32
}

///|
pub extend RunReport with Eq::{not_equal, equal}

///|
pub extend RunReport with Debug::{to_repr}

///|
/// A failure and the evidence available at that point. Replay the symbolic
/// commands to reproduce a case and inspect the history to see what the system
/// returned.
#derive(Eq, Debug)
pub(all) enum RunFailure[MSym, MCon, CSym, CCon, RSym, RCon] {
  // A configuration value is outside its allowed range.
  InvalidConfig(String)
  // Symbolic generation failed before a runnable program was available.
  GenerationFailed(
    failure~ : GenerationFailure[MSym, CSym, RSym],
    shrinks~ : Int32,
    shrink_rounds~ : Int32,
  )
  // The mutable system under test could not be initialized.
  InitFailed(
    commands~ : Commands[CSym, RSym],
    message~ : String,
    shrinks~ : Int32,
    shrink_rounds~ : Int32,
  )
  // The command refers to an unbound variable.
  ReifyFailed(
    step_index~ : Int32,
    symbolic_command~ : CSym,
    error~ : EnvError,
    commands~ : Commands[CSym, RSym],
    history~ : History[CCon, RCon],
    shrinks~ : Int32,
    shrink_rounds~ : Int32,
  )
  // `run_command` raised while executing the concrete command.
  ExecutionFailed(
    step_index~ : Int32,
    command~ : CCon,
    symbolic_command~ : CSym,
    model~ : MCon,
    commands~ : Commands[CSym, RSym],
    history~ : History[CCon, RCon],
    message~ : String,
    shrinks~ : Int32,
    shrink_rounds~ : Int32,
  )
  // Binding the actual response to the predicted variables failed.
  BindFailed(
    step_index~ : Int32,
    symbolic_response~ : RSym,
    response~ : RCon,
    error~ : BindError,
    commands~ : Commands[CSym, RSym],
    history~ : History[CCon, RCon],
    shrinks~ : Int32,
    shrink_rounds~ : Int32,
  )
  // The model rejected the concrete response for this command.
  PostconditionFailed(
    step_index~ : Int32,
    command~ : CCon,
    symbolic_command~ : CSym,
    response~ : RCon,
    model~ : MCon,
    next_model~ : MCon,
    logic~ : Logic,
    commands~ : Commands[CSym, RSym],
    history~ : History[CCon, RCon],
    shrinks~ : Int32,
    shrink_rounds~ : Int32,
  )
  // The model-wide invariant failed after a successful command transition.
  InvariantBroken(
    step_index~ : Int32,
    model~ : MCon,
    logic~ : Logic,
    commands~ : Commands[CSym, RSym],
    history~ : History[CCon, RCon],
    shrinks~ : Int32,
    shrink_rounds~ : Int32,
  )
  // Cleanup raised after replay. The command history is still preserved.
  CleanupFailed(
    commands~ : Commands[CSym, RSym],
    history~ : History[CCon, RCon],
    message~ : String,
    shrinks~ : Int32,
    shrink_rounds~ : Int32,
  )
  // Execution succeeded, but required labels or command names were not covered.
  CoverageFailed(
    commands~ : Commands[CSym, RSym],
    history~ : History[CCon, RCon],
    missing_labels~ : Array[String],
    missing_command_names~ : Array[String],
    shrinks~ : Int32,
    shrink_rounds~ : Int32,
  )
}

///|
pub extend RunFailure with Eq::{not_equal, equal}

///|
pub extend RunFailure with Debug::{to_repr}

///|
// Store the error as text in the failure report.
fn error_message(error : Error) -> String {
  error.to_string()
}

///|
// Rewrites the shrink counters inside a failure after minimization has finished.
fn[MSym, MCon, CSym, CCon, RSym, RCon] with_shrink_stats(
  failure : RunFailure[MSym, MCon, CSym, CCon, RSym, RCon],
  shrinks : Int32,
  shrink_rounds : Int32,
) -> RunFailure[MSym, MCon, CSym, CCon, RSym, RCon] {
  match failure {
    InvalidConfig(message) => InvalidConfig(message)
    GenerationFailed(failure~, ..) =>
      GenerationFailed(failure~, shrinks~, shrink_rounds~)
    InitFailed(commands~, message~, ..) =>
      InitFailed(commands~, message~, shrinks~, shrink_rounds~)
    ReifyFailed(step_index~, symbolic_command~, error~, commands~, history~, ..) =>
      ReifyFailed(
        step_index~,
        symbolic_command~,
        error~,
        commands~,
        history~,
        shrinks~,
        shrink_rounds~,
      )
    ExecutionFailed(
      step_index~,
      command~,
      symbolic_command~,
      model~,
      commands~,
      history~,
      message~,
      ..
    ) =>
      ExecutionFailed(
        step_index~,
        command~,
        symbolic_command~,
        model~,
        commands~,
        history~,
        message~,
        shrinks~,
        shrink_rounds~,
      )
    BindFailed(
      step_index~,
      symbolic_response~,
      response~,
      error~,
      commands~,
      history~,
      ..
    ) =>
      BindFailed(
        step_index~,
        symbolic_response~,
        response~,
        error~,
        commands~,
        history~,
        shrinks~,
        shrink_rounds~,
      )
    PostconditionFailed(
      step_index~,
      command~,
      symbolic_command~,
      response~,
      model~,
      next_model~,
      logic~,
      commands~,
      history~,
      ..
    ) =>
      PostconditionFailed(
        step_index~,
        command~,
        symbolic_command~,
        response~,
        model~,
        next_model~,
        logic~,
        commands~,
        history~,
        shrinks~,
        shrink_rounds~,
      )
    InvariantBroken(step_index~, model~, logic~, commands~, history~, ..) =>
      InvariantBroken(
        step_index~,
        model~,
        logic~,
        commands~,
        history~,
        shrinks~,
        shrink_rounds~,
      )
    CleanupFailed(commands~, history~, message~, ..) =>
      CleanupFailed(commands~, history~, message~, shrinks~, shrink_rounds~)
    CoverageFailed(
      commands~,
      history~,
      missing_labels~,
      missing_command_names~,
      ..
    ) =>
      CoverageFailed(
        commands~,
        history~,
        missing_labels~,
        missing_command_names~,
        shrinks~,
        shrink_rounds~,
      )
  }
}

///|
// Preserve the original failure even if cleanup also raises.
fn[S, MCon] cleanup_after_failure(
  cleanup : (MCon, S) -> Unit raise,
  model : MCon,
  system : S,
) -> Unit {
  try cleanup(model, system) catch {
    _ => ()
  } noraise {
    _ => ()
  }
}

///|
// Computes missing required labels after replay.
fn missing_required_values(
  required : Array[String],
  values : Array[String],
) -> Array[String] {
  let missing : Array[String] = []
  for required_value in required {
    if !contains_string(values, required_value) {
      missing.push(required_value)
    }
  }
  missing
}

///|
/// Replays a program that has already passed symbolic preconditions. For each
/// command, resolve its references, record the call and check the response
/// against the previous model. Bind new values and check the invariant on the
/// updated model. After cleanup, check the required labels and command names.
pub fn[MSym, MCon, CSym, CCon, RSym, RCon, V, S] run_commands(
  spec : StateMachine[MSym, MCon, CSym, CCon, RSym, RCon, V, S],
  commands : Commands[CSym, RSym],
  config~ : RunConfig = RunConfig::default(),
) -> Result[
  RunReport[CSym, RSym, CCon, RCon],
  RunFailure[MSym, MCon, CSym, CCon, RSym, RCon],
] {
  match validate_generation_config(config) {
    Some(message) => Err(InvalidConfig(message))
    None => {
      let system_result = try (spec.init_system)() catch {
        error => Err(error_message(error))
      } noraise {
        system => Ok(system)
      }
      match system_result {
        Err(message) =>
          Err(InitFailed(commands~, message~, shrinks=0, shrink_rounds=0))
        Ok(system) => {
          let initial_history : History[CCon, RCon] = History::empty()
          let labels : Array[String] = []
          for step_index = 0, model = (spec.init_concrete_model)(), environment = Environment::empty(), history = initial_history; step_index <
             commands.commands.length(); {
            let symbolic = commands.commands[step_index]
            // Resolve each variable using values returned by earlier commands.
            match (spec.reify_command)(symbolic.command, environment) {
              Err(error) => {
                cleanup_after_failure(spec.cleanup, model, system)
                break Err(
                  ReifyFailed(
                    step_index~,
                    symbolic_command=symbolic.command,
                    error~,
                    commands~,
                    history~,
                    shrinks=0,
                    shrink_rounds=0,
                  ),
                )
              }
              Ok(concrete_command) => {
                let pid = Pid::{ id: step_index, }
                let invoked = history.push(
                  Invocation(pid~, command=concrete_command),
                )
                // An exception ends the invocation and stays in the history.
                let run_result = try
                  (spec.run_command)(concrete_command, system)
                catch {
                  error => Err(error_message(error))
                } noraise {
                  response => Ok(response)
                }
                match run_result {
                  Err(message) => {
                    let failed_history = invoked.push(Exception(pid~, message~))
                    cleanup_after_failure(spec.cleanup, model, system)
                    break Err(
                      ExecutionFailed(
                        step_index~,
                        command=concrete_command,
                        symbolic_command=symbolic.command,
                        model~,
                        commands~,
                        history=failed_history,
                        message~,
                        shrinks=0,
                        shrink_rounds=0,
                      ),
                    )
                  }
                  Ok(concrete_response) => {
                    let responded = invoked.push(
                      Response(pid~, response=concrete_response),
                    )
                    // Compute both states for the failure report. The
                    // postcondition uses the earlier state.
                    let next_model = (spec.transition_concrete)(
                      model, concrete_command, concrete_response,
                    )
                    let postcondition = (spec.postcondition)(
                      model, concrete_command, concrete_response,
                    )
                    if !postcondition.eval() {
                      cleanup_after_failure(spec.cleanup, model, system)
                      break Err(
                        PostconditionFailed(
                          step_index~,
                          command=concrete_command,
                          symbolic_command=symbolic.command,
                          response=concrete_response,
                          model~,
                          next_model~,
                          logic=postcondition,
                          commands~,
                          history=responded,
                          shrinks=0,
                          shrink_rounds=0,
                        ),
                      )
                    }
                    match
                      (spec.bind_response)(
                        symbolic.response,
                        concrete_response,
                        environment,
                      ) {
                      Err(error) => {
                        cleanup_after_failure(spec.cleanup, model, system)
                        break Err(
                          BindFailed(
                            step_index~,
                            symbolic_response=symbolic.response,
                            response=concrete_response,
                            error~,
                            commands~,
                            history=responded,
                            shrinks=0,
                            shrink_rounds=0,
                          ),
                        )
                      }
                      Ok(next_environment) => {
                        // The invariant applies to the new state.
                        let invariant = (spec.invariant)(next_model)
                        if !invariant.eval() {
                          cleanup_after_failure(
                            spec.cleanup,
                            next_model,
                            system,
                          )
                          break Err(
                            InvariantBroken(
                              step_index~,
                              model=next_model,
                              logic=invariant,
                              commands~,
                              history=responded,
                              shrinks=0,
                              shrink_rounds=0,
                            ),
                          )
                        }
                        for
                          label in (spec.label)(
                            model, concrete_command, concrete_response,
                          ) {
                          labels.push(label)
                        }
                        continue step_index + 1,
                          next_model,
                          next_environment,
                          responded
                      }
                    }
                  }
                }
              }
            }
          } nobreak {
            let cleanup_result = try (spec.cleanup)(model, system) catch {
              error => Err(error_message(error))
            } noraise {
              _ => Ok(())
            }
            match cleanup_result {
              Err(message) =>
                Err(
                  CleanupFailed(
                    commands~,
                    history~,
                    message~,
                    shrinks=0,
                    shrink_rounds=0,
                  ),
                )
              Ok(_) => {
                // Check coverage once the program and cleanup have succeeded.
                let unique_labels = collect_labels(labels)
                let distribution = command_names(commands, spec.command_name)
                let missing_labels = missing_required_values(
                  config.required_labels,
                  unique_labels,
                )
                let missing_command_names = cover_command_names(
                  distribution,
                  config.required_command_names,
                )
                if missing_labels.length() > 0 ||
                  missing_command_names.length() > 0 {
                  Err(
                    CoverageFailed(
                      commands~,
                      history~,
                      missing_labels~,
                      missing_command_names~,
                      shrinks=0,
                      shrink_rounds=0,
                    ),
                  )
                } else {
                  Ok({
                    seed: config.seed,
                    cases_run: 1,
                    commands_run: commands.length(),
                    commands,
                    history,
                    labels: unique_labels,
                    command_distribution: distribution,
                    shrinks: 0,
                    shrink_rounds: 0,
                  })
                }
              }
            }
          }
        }
      }
    }
  }
}

///|
/// Runs a saved symbolic program with the same checks as `run_commands`.
pub fn[MSym, MCon, CSym, CCon, RSym, RCon, V, S] replay(
  spec : StateMachine[MSym, MCon, CSym, CCon, RSym, RCon, V, S],
  commands : Commands[CSym, RSym],
  config~ : RunConfig = RunConfig::default(),
) -> Result[
  RunReport[CSym, RSym, CCon, RCon],
  RunFailure[MSym, MCon, CSym, CCon, RSym, RCon],
] {
  run_commands(spec, commands, config~)
}

///|
// Minimizes a failing program by repeatedly accepting the first smaller
// candidate that still fails.
fn[MSym, MCon, CSym, CCon, RSym, RCon, V, S] shrink_failure(
  spec : StateMachine[MSym, MCon, CSym, CCon, RSym, RCon, V, S],
  commands : Commands[CSym, RSym],
  config : RunConfig,
) -> (Commands[CSym, RSym], Int32, Int32) {
  for round = 0, current = commands, shrinks = 0; round <
     config.max_shrink_rounds &&
     shrinks < config.max_shrinks; {
    let candidates = shrink_commands_once(spec, current)
    let next = first_failing_candidate(spec, candidates, config)
    match next {
      None => break (current, shrinks, round)
      Some(candidate) => continue round + 1, candidate, shrinks + 1
    }
  } nobreak {
    (current, shrinks, config.max_shrink_rounds)
  }
}

///|
/// Generates and runs cases using `config.seed + case_index`. Stops at the
/// first failure. With shrinking enabled, replay failures trigger a search for
/// a smaller failing program. Coverage failures retain the full case.
pub fn[MSym, MCon, CSym, CCon, RSym, RCon, V, S] check(
  spec : StateMachine[MSym, MCon, CSym, CCon, RSym, RCon, V, S],
  config~ : RunConfig = RunConfig::default(),
) -> Result[
  RunReport[CSym, RSym, CCon, RCon],
  RunFailure[MSym, MCon, CSym, CCon, RSym, RCon],
] {
  match validate_generation_config(config) {
    Some(message) => Err(InvalidConfig(message))
    None =>
      for case_index = 0, commands_run = 0, last_report = None; case_index <
         config.cases; {
        let case_seed = config.seed + case_index.to_uint64()
        match generate_commands_with_seed(spec, config~, seed=case_seed) {
          Err(failure) =>
            break Err(GenerationFailed(failure~, shrinks=0, shrink_rounds=0))
          Ok(commands) =>
            match run_commands(spec, commands, config~) {
              Ok(report) =>
                continue case_index + 1,
                  commands_run + report.commands_run,
                  Some(report)
              Err(failure) =>
                if failure is CoverageFailed(..) {
                  break Err(failure)
                } else if config.shrink {
                  let (shrunk, shrinks, rounds) = shrink_failure(
                    spec, commands, config,
                  )
                  match run_commands(spec, shrunk, config~) {
                    Ok(_) =>
                      break Err(with_shrink_stats(failure, shrinks, rounds))
                    Err(final_failure) =>
                      break Err(
                        with_shrink_stats(final_failure, shrinks, rounds),
                      )
                  }
                } else {
                  break Err(failure)
                }
            }
        }
      } nobreak {
        match last_report {
          Some(report) =>
            Ok({
              seed: config.seed,
              cases_run: config.cases,
              commands_run,
              commands: report.commands,
              history: report.history,
              labels: report.labels,
              command_distribution: report.command_distribution,
              shrinks: 0,
              shrink_rounds: 0,
            })
          None =>
            Ok({
              seed: config.seed,
              cases_run: config.cases,
              commands_run,
              commands: Commands::empty(),
              history: History::empty(),
              labels: [],
              command_distribution: [],
              shrinks: 0,
              shrink_rounds: 0,
            })
        }
      }
  }
}

///|
/// Returns the report or fails the test on the first error from `check`.
pub fn[
  MSym : @debug.Debug,
  MCon : @debug.Debug,
  CSym : @debug.Debug,
  CCon : @debug.Debug,
  RSym : @debug.Debug,
  RCon : @debug.Debug,
  V,
  S,
] assert_check(
  spec : StateMachine[MSym, MCon, CSym, CCon, RSym, RCon, V, S],
  config~ : RunConfig = RunConfig::default(),
) -> RunReport[CSym, RSym, CCon, RCon] raise {
  match check(spec, config~) {
    Ok(report) => report
    Err(failure) =>
      fail("state machine check failed: \{@debug.to_string(failure)}")
  }
}

///|
/// Replays a regression case and fails the test if replay returns an error.
pub fn[
  MSym : @debug.Debug,
  MCon : @debug.Debug,
  CSym : @debug.Debug,
  CCon : @debug.Debug,
  RSym : @debug.Debug,
  RCon : @debug.Debug,
  V,
  S,
] assert_replay(
  spec : StateMachine[MSym, MCon, CSym, CCon, RSym, RCon, V, S],
  commands : Commands[CSym, RSym],
  config~ : RunConfig = RunConfig::default(),
) -> RunReport[CSym, RSym, CCon, RCon] raise {
  match replay(spec, commands, config~) {
    Ok(report) => report
    Err(failure) =>
      fail("state machine replay failed: \{@debug.to_string(failure)}")
  }
}
