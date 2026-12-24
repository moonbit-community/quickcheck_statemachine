///|
/// Pairs a call with its response or exception. Sequential replay uses the step
/// index. Concurrent calls keep their own IDs even when they finish out of
/// order.
#derive(Eq, Hash, Debug)
pub(all) struct Pid {
  id : Int32
}

///|
pub extend Pid with Eq::{not_equal, equal}

///|
pub extend Pid with Hash::{hash, hash_combine}

///|
pub extend Pid with Debug::{to_repr}

///|
/// An invocation starts a call. A response or exception ends it.
#derive(Eq, Debug)
pub(all) enum HistoryEvent[C, R] {
  Invocation(pid~ : Pid, command~ : C)
  Response(pid~ : Pid, response~ : R)
  Exception(pid~ : Pid, message~ : String)
}

///|
pub extend HistoryEvent with Eq::{not_equal, equal}

///|
pub extend HistoryEvent with Debug::{to_repr}

///|
/// Events in the order they occurred. The async runner uses this order to
/// determine which calls overlapped.
#derive(Eq, Debug)
pub(all) struct History[C, R] {
  events : Array[HistoryEvent[C, R]]
}

///|
pub extend History with Eq::{not_equal, equal}

///|
pub extend History with Debug::{to_repr}

///|
/// Creates an empty execution trace.
pub fn[C, R] History::empty() -> History[C, R] {
  { events: [], }
}

///|
/// Returns a copy of the trace with one more event appended.
pub fn[C, R] History::push(
  self : History[C, R],
  event : HistoryEvent[C, R],
) -> History[C, R] {
  let events = self.events.copy()
  events.push(event)
  { events, }
}

///|
/// A call paired with its response or exception.
#derive(Eq, Debug)
pub(all) struct Operation[C, R] {
  pid : Pid
  command : C
  response : R?
  exception : String?
}

///|
pub extend Operation with Eq::{not_equal, equal}

///|
pub extend Operation with Debug::{to_repr}

///|
/// Matches each terminal event to the most recent unfinished call with the same
/// process ID.
pub fn[C, R] make_operations(history : History[C, R]) -> Array[Operation[C, R]] {
  let operations : Array[Operation[C, R]] = []
  for event in history.events {
    match event {
      Invocation(pid~, command~) =>
        operations.push({ pid, command, response: None, exception: None, })
      Response(pid~, response~) =>
        for index = operations.length() - 1; index >= 0; {
          if operations[index].pid == pid && operations[index].response is None {
            operations[index] = {
              pid,
              command: operations[index].command,
              response: Some(response),
              exception: None,
            }
            break
          } else {
            continue index - 1
          }
        }
      Exception(pid~, message~) =>
        for index = operations.length() - 1; index >= 0; {
          if operations[index].pid == pid && operations[index].exception is None {
            operations[index] = {
              pid,
              command: operations[index].command,
              response: None,
              exception: Some(message),
            }
            break
          } else {
            continue index - 1
          }
        }
    }
  }
  operations
}
