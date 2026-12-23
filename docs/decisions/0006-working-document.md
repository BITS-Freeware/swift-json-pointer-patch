# 0006 — A Working Document for Applying Patches

## Context

`JSONValue` keeps the members of an object in an array, in order, so finding
one is a search from the start. Applying a patch searched the parent of every
operation. A patch that adds 40,000 members to an object took 44 seconds, and
the time grew with the square of the length, for a document of 1 MB.

## Decision

`apply` edits a `WorkingDocument`. A container is opened, which makes it a
mutable object of its own, when a path first goes through it. An opened object
builds an index of its keys after a few searches. Everything that no path
visits stays a `JSONValue`. The result is put together once, at the end.

`JSONValue` itself does not change: an index in every object would cost
memory and time in the common case of small objects.

## Consequences

- A patch takes time in proportion to its length and to the containers it
  opens. The patch above takes 0.03 seconds.
- `copy` and `test` put the value they read together, so they cost as much as
  its size. The limit on copied values (0005) bounds that.
- Objects built in code with the same key twice are searched without an index,
  so that the first member still counts.
