///|
/// Errors from resolving references or merging bindings.
#derive(Eq, Debug)
pub(all) enum EnvError {
  // The command refers to a variable missing from the environment.
  MissingVar(Var)
  // Both environments contain the same variable.
  DuplicateVar(Var)
}

///|
pub extend EnvError with Eq::{not_equal, equal}

///|
pub extend EnvError with Debug::{to_repr}

///|
/// Errors from matching an observed response to a predicted one.
#derive(Eq, Debug)
pub(all) enum BindError {
  // A message from the binding callback, such as an unexpected response type.
  BindMessage(String)
  // The number of returned values differs from the number of fresh variables.
  BindVarCountMismatch(expected~ : Int32, actual~ : Int32)
}

///|
pub extend BindError with Eq::{not_equal, equal}

///|
pub extend BindError with Debug::{to_repr}

///|
/// Maps symbolic variables to runtime values. During replay, `bind_response`
/// records each new value and `reify_command` looks it up for later commands.
#derive(Debug)
pub(all) struct Environment[V] {
  bindings : Map[Var, V]
}

///|
pub extend Environment with Debug::{to_repr}

///|
/// Creates an empty execution environment.
pub fn[V] Environment::empty() -> Environment[V] {
  { bindings: Map([]), }
}

///|
/// Returns a copy with the binding added or replaced. Use `merge` to detect
/// duplicates.
pub fn[V] Environment::insert(
  self : Environment[V],
  variable : Var,
  value : V,
) -> Environment[V] {
  let bindings = self.bindings.copy()
  bindings[variable] = value
  { bindings, }
}

///|
/// Looks up a variable and reports an error if it is missing.
pub fn[V] Environment::lookup(
  self : Environment[V],
  variable : Var,
) -> Result[V, EnvError] {
  match self.bindings.get(variable) {
    Some(value) => Ok(value)
    None => Err(MissingVar(variable))
  }
}

///|
/// Returns `None` for an unbound variable.
pub fn[V] Environment::get(self : Environment[V], variable : Var) -> V? {
  self.bindings.get(variable)
}

///|
/// Checks whether a symbolic variable is already bound.
pub fn[V] Environment::contains(self : Environment[V], variable : Var) -> Bool {
  self.bindings.contains(variable)
}

///|
/// Combines two environments. A variable present in both causes an error.
pub fn[V] Environment::merge(
  self : Environment[V],
  other : Environment[V],
) -> Result[Environment[V], EnvError] {
  let bindings = self.bindings.copy()
  for variable, value in other.bindings {
    if bindings.contains(variable) {
      return Err(DuplicateVar(variable))
    }
    bindings[variable] = value
  }
  Ok({ bindings, })
}

///|
/// Returns the number of symbolic variables with concrete bindings.
pub fn[V] Environment::length(self : Environment[V]) -> Int32 {
  self.bindings.length()
}
