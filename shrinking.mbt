///|
/// Number of successful shrink steps and rounds used to minimize a failure.
#derive(Eq, Debug)
pub(all) struct ShrinkStats {
  shrinks : Int32
  rounds : Int32
}

///|
pub extend ShrinkStats with Eq::{not_equal, equal}

///|
pub extend ShrinkStats with Debug::{to_repr}

///|
// Each original variable needs a matching variable in the rebuilt response.
fn vars_match(old_vars : Array[Var], new_vars : Array[Var]) -> Bool {
  old_vars.length() == new_vars.length()
}

///|
// Map variables by position so later commands can refer to the rebuilt
// response.
fn extend_scope(
  scope : Map[Var, Var],
  old_vars : Array[Var],
  new_vars : Array[Var],
) -> Map[Var, Var] {
  let next = scope.copy()
  for index in 0..<old_vars.length() {
    next[old_vars[index]] = new_vars[index]
  }
  next
}

///|
/// Rebuilds an edited program from the initial symbolic model. Each step remaps
/// references, checks the precondition and calls `mock` to advance the model. A
/// missing dependency, rejected command or change in variable count invalidates
/// the candidate.
pub fn[MSym, MCon, CSym, CCon, RSym, RCon, V, S] shrink_and_validate(
  spec : StateMachine[MSym, MCon, CSym, CCon, RSym, RCon, V, S],
  commands : Commands[CSym, RSym],
) -> Commands[CSym, RSym]? {
  let rebuilt : Array[Command[CSym, RSym]] = []
  for index = 0, model = (spec.init_symbolic_model)(), gen_sym = GenSym::new(), scope = Map([],
        ); index < commands.commands.length(); {
    let old = commands.commands[index]
    // The specification knows which command fields contain references.
    match (spec.remap_command)(old.command, scope) {
      None => break None
      Some(new_command) => {
        let precondition = (spec.precondition)(model, new_command)
        if !precondition.eval() {
          break None
        }
        let (new_response, next_gen_sym) = (spec.mock)(
          model, new_command, gen_sym,
        )
        let new_vars = (spec.response_vars)(new_response)
        // Pair the old and new variables in response order.
        if !vars_match(old.vars, new_vars) {
          break None
        }
        let command = Command::{
          command: new_command,
          response: new_response,
          vars: new_vars,
        }
        rebuilt.push(command)
        let next_scope = extend_scope(scope, old.vars, new_vars)
        let next_model = (spec.transition_symbolic)(
          model,
          command.command,
          command.response,
        )
        continue index + 1, next_model, next_gen_sym, next_scope
      }
    }
  } nobreak {
    Some({ commands: rebuilt, })
  }
}

///|
// Remove one command for the first pass.
fn[CSym, RSym] without_index(
  commands : Commands[CSym, RSym],
  index : Int32,
) -> Commands[CSym, RSym] {
  let next : Array[Command[CSym, RSym]] = []
  for i, command in commands.commands {
    if i != index {
      next.push(command)
    }
  }
  { commands: next, }
}

///|
// Try one replacement from the command shrinker.
fn[CSym, RSym] replace_index(
  commands : Commands[CSym, RSym],
  index : Int32,
  command : Command[CSym, RSym],
) -> Commands[CSym, RSym] {
  let next = commands.commands.copy()
  next[index] = command
  { commands: next, }
}

///|
/// Tries deleting individual commands first, then replacing them with
/// alternatives from `shrinker`. Returns the programs that pass
/// `shrink_and_validate`, in that order.
pub fn[MSym, MCon, CSym, CCon, RSym, RCon, V, S] shrink_commands_once(
  spec : StateMachine[MSym, MCon, CSym, CCon, RSym, RCon, V, S],
  commands : Commands[CSym, RSym],
) -> Array[Commands[CSym, RSym]] {
  let candidates : Array[Commands[CSym, RSym]] = []
  for index in 0..<commands.commands.length() {
    match shrink_and_validate(spec, without_index(commands, index)) {
      Some(candidate) => candidates.push(candidate)
      None => ()
    }
  }
  for index = 0, model = (spec.init_symbolic_model)(), gen_sym = GenSym::new(); index <
     commands.commands.length(); {
    let old = commands.commands[index]
    // Give the shrinker the same model the generator saw at this step.
    for smaller in (spec.shrinker)(model, old.command) {
      let (new_response, _) = (spec.mock)(model, smaller, gen_sym)
      let new_vars = (spec.response_vars)(new_response)
      if vars_match(old.vars, new_vars) {
        let replacement = Command::{
          command: smaller,
          response: new_response,
          vars: new_vars,
        }
        match
          shrink_and_validate(spec, replace_index(commands, index, replacement)) {
          Some(candidate) => candidates.push(candidate)
          None => ()
        }
      }
    }
    let (_, next_gen_sym) = (spec.mock)(model, old.command, gen_sym)
    let next_model = (spec.transition_symbolic)(
      model,
      old.command,
      old.response,
    )
    continue index + 1, next_model, next_gen_sym
  } nobreak {
    candidates
  }
}

///|
/// Returns the first failing candidate in the supplied order.
pub fn[MSym, MCon, CSym, CCon, RSym, RCon, V, S] first_failing_candidate(
  spec : StateMachine[MSym, MCon, CSym, CCon, RSym, RCon, V, S],
  candidates : Array[Commands[CSym, RSym]],
  config : RunConfig,
) -> Commands[CSym, RSym]? {
  for candidate in candidates {
    match run_commands(spec, candidate, config~) {
      Err(_) => return Some(candidate)
      Ok(_) => ()
    }
  }
  None
}
