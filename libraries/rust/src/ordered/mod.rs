//! Persistent ordered edits for hosts that already have sampled values.
mod changes;
mod tape;

pub use changes::{Cache, Entry, Rank, Splice, Work, execute};
pub use tape::Tape;
