///|
/// A placeholder for a value that an earlier command will return, such as a
/// file handle.
#derive(Eq, Hash, Debug)
pub(all) struct Var {
  id : Int32
}

///|
pub extend Var with Eq::{not_equal, equal}

///|
pub extend Var with Hash::{hash, hash_combine}

///|
pub extend Var with Debug::{to_repr}

///|
/// Formats the variable for a command trace.
pub fn Var::to_string(self : Var) -> String {
  "v\{self.id}"
}

///|
/// A reference to a resource. For example, a generated read can name the
/// variable from an earlier open. Replay replaces that variable with the file
/// handle returned by the system.
#derive(Eq, Debug)
pub(all) enum Ref[V] {
  // Variable allocated by `mock`.
  Symbolic(Var)
  // Value resolved through the execution environment.
  Concrete(V)
}

///|
pub extend Ref with Eq::{not_equal, equal}

///|
pub extend Ref with Debug::{to_repr}

///|
/// Allocates variables in a predictable order so rebuilding the same prefix
/// during shrinking gives it the same names.
#derive(Eq, Debug)
pub(all) struct GenSym {
  mut next : Int32
}

///|
pub extend GenSym with Eq::{not_equal, equal}

///|
pub extend GenSym with Debug::{to_repr}

///|
/// Creates a fresh symbolic-variable supply starting at `v0`.
pub fn GenSym::new() -> GenSym {
  { next: 0, }
}

///|
/// Allocates one variable and returns the advanced supply.
pub fn GenSym::fresh(self : GenSym) -> (Var, GenSym) {
  let fresh_var = Var::{ id: self.next, }
  self.next = self.next + 1
  (fresh_var, self)
}
