# Review Checklist

## Structure

- Is the code grouped by what the user is doing, with its interface, state, and behavior close together?
- Does each new abstraction stand for something real, and not only code that looked alike?
- Did anything go into `Shared/` that only one feature uses?
- Are names concrete, with no `Services`, `Managers`, `Helpers`, or `Utilities`?
- If a large file grew, could part of it be a small collaborator beside it?

## Never losing work

- Can this overwrite a change the user hasn't seen?
- Does anything but a save, or a command that says it saves, write to a project's file?
- What happens to unsaved edits if the app, the runner, or the connection dies halfway through?
- Do tests compare the text before and after, byte for byte?

## Speed and idling

- Can typing now wait on the disk, the runner, or the main thread?
- Does anything poll, or keep running with nothing to do?
- Were the text view, the core, or opening files changed? If so, were they measured against §6 of the plan?

## The parts

- If the protocol changed, did the spec, the fixtures, and all three clients change together?
- Does behavior that every platform needs live in the core?
- Is every new command in the shared list?
- Do new colors work in light and dark mode?

## Security

- Is anything new reachable without signing in, or on an address the user didn't turn on?
- Would it still be safe with the runner's port open to the internet?
- Can an untrusted project make anything run?
- Can anything but a person answer a question about trust, pairing, or installing a tool?
- Could a secret, file contents, a path, or a project's name end up in a log or an error message?
- Does each refusal have a test?
- Is there any bypass, even one meant only for testing?

## Finishing

- Does `Scripts/build-and-test.sh` pass on a Mac, and on Linux too if the core, the runner, or the Linux app changed?
- Was the change tried in the running app, or in an installed build if it touches permissions, signing, or the runner's registration?
