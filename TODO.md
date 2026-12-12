# To Do

## Features

- issues/7: provide interactive oxs shell
- issues/13: Option to provide alternative router.db file for scripts usage
- issues/19: print name of the command when executing oxs
- issues/32: handle a confirm prompt with oxidized-script

## Bugs

- if writing the output fails when running on several nodes (e.g. stdout is a
  pipe whose reader has exited: `oxs -g core 'show run' | head`), oxs exits
  but nodes that are still running are not stopped: they finish their
  commands in the background and their output is lost.  See "Known issue" in
  README.md.  Fixing this means collecting all child PIDs, killing them and
  then carefully reaping the output.  Unclear that the cost of implementing
  this is worth the benefit.  Forking, pipes, signal management and issuing
  commands to other devices are all messy.
