# Changelog

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Added
- -n/--nodes option to run commands on a list of nodes (@nickhilliard)
- TODO.md - a list of future aspirations for some brave spirit with both time and willingness
- prepare minitest / mocha test framework, following oxidized (@nickhilliard)
- unit tests for the CLI, Oxidized::Script, Forker and --list-models (@nickhilliard)

### Changed
- require oxidized 1.x (@nickhilliard)
- Oxidized::Script no longer accepts the :ostype and :group options, which it ignored; passing them raises InvalidOption (@nickhilliard)
- -o/--ostype selects nodes whose model is exactly the one given, ignoring case: ios no longer also matches iosxr, and it is no longer a regular expression. Give several models separated by commas or by repeating -o, e.g. -o ios,iosxr (@nickhilliard)
- -u/-p: with credentials lists in Oxidized (ytti/oxidized#3993), set the credentials with `Node#credentials=`; older Oxidized versions still use `auth[:username]` and `auth[:password]` (@kamahat)
- oxs exits with a non-zero status when it fails.  It previously always
  exited 0, so scripts relying on that may need updating (@nickhilliard)
- errors from individual nodes in group, regex, ostype or --nodes mode are printed to stderr instead of stdout (@nickhilliard)

### Fixed
- library use of Oxidized::Script no longer needs Oxidized::Config.load or fails with "uninitialized class variable @@asetus", as Oxidized 1.0 and later load their configuration on first use (#1, #3) (@nickhilliard)
- -x commands are read once before forking, so `-x -` (stdin) is sent to every node, not just the first (@nickhilliard)
- crash on startup due to source_node_transform not being initialized (@nickhilliard,@sorano)
- fixed --list-models (@nickhilliard)
- return exception if group, regex, ostype or --nodes selection returns no hosts (@nickhilliard)
- Remove Oxidized.setup_logger from CLI initialization (@nickhilliard)
- don't delete backups of obsolete nodes from oxidized output when output.clean_obsolete_nodes is enabled (@nickhilliard)
- fix incorrect stack trace for bogus command-line options (@nickhilliard)
- oxs shows the backtrace of an error when debug is set in the Oxidized config or -d is combined with other short options (-dv) (@nickhilliard)
- output from nodes run in parallel (--threads) no longer gets interleaved (@nickhilliard)
- --threads 0 or less no longer fails with "No child processes"; it is treated as 1 (@nickhilliard)
- -t/--timeout was not applied correctly in the code (@nickhilliard)
- -e/--enable overrides an enable password set in the source or in the group or model configuration (@nickhilliard)
- --dryrun without --group, --nodes, --regex or --ostype is an error; it listed every node in the source (@nickhilliard)
- when the output cannot be written while running on several nodes (e.g. `oxs -g core 'show run' | head`), oxs stops the nodes that are still running instead of leaving them running in the background (@nickhilliard)
- "unable to connect" is followed by the reason each input (ssh, telnet, ...) failed, e.g. a refused connection or a rejected login (@nickhilliard)
- Oxidized::Script.new no longer empties the options hash it is given (@nickhilliard)
- --list-nodes no longer prints each node's password and other internal variables: it lists only the IP address, group, model, inputs and timeout (@nickhilliard)
- --protocols is set on a per-node basis. I.e. it overrides the value set for the group or model.  An unknown protocol is reported as such (@nickhilliard)
- --help: the descriptions of -g, -t, -r, -x, --regex, --dryrun, --no-trim, -d and --terse say what the options actually do (@nickhilliard)

## [0.7.0 - 2025-01-21]

### Added
- Added no-trim option (@Gman98ish)
- added rubocop config (@wk)
- added Github Actions from ytti/oxidized (@aschaber1)

### Fixed
- Normalise file permissions before push (@ytti)
- update gemspec dependencies (@nickhilliard)
- updates + sanity checking on gh actions (@nickhilliard)

## [0.6.0 - 2018-12-16]

### Added
- Implemented combination of regex with ostype (@LarsKollstedt)

### Fixed
- refactor some code (@ytti)
- updated oxidized dependency (@ytti)

## [0.5.1 - 2018-06-03]

### Fixed
- fixed oxidized dependency (@ytti)

## [0.5.0 - 2017-11-01]

### Fixed
- adding in sync for stdout giving more control over individual changes (@nertwork)

## 0.4.0
- FEATURE on --ostype to get a list of nodes that match a particular OS Type (junos, routeros, ios) (by InsaneSplash)

## 0.3.1
- FEATURE on --dryrun to get a list of nodes without running a command (by @nertwork)
- BUGFIX: errors with large config files running in ruby threads - forking instead (by @nertwork)

## 0.3.0
- FEATURE on --regex to run commands on hosts matching a regex (by @nertwork)
- FEATURE on -g to run commands on entire group (by @nertwork)
- FEATURE on -r to thread commands run on entire group (by @nertwork)
- BUGFIX: fix for replacing escaped newlines in config files (by @nertwork)

## 0.2.0
- FEATURE on -x disable ssh exec mode (by @nickhilliard)

## 0.1.2
- BUGFIX: fix for oxidized refactored code

## 0.1.1
- BUGFIX: initialize manager only once
