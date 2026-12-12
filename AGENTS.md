# AGENTS.md

Guidance for AI coding agents working in the oxidized-script repository. Human
contributors should read [README.md](README.md) and the
[pull request template](.github/PULL_REQUEST_TEMPLATE.md).

## Project overview

oxidized-script provides `oxs`, a RANCID `clogin`-like command-line tool, and a
small Ruby library for running commands on network devices. It is a thin layer
on top of [Oxidized](https://github.com/ytti/oxidized): it reuses Oxidized's
configuration, node source, models (device types) and inputs (ssh, telnet, ...)
instead of implementing its own.

Layout:

- [bin/oxs](bin/oxs) – CLI entry point.
- [lib/oxidized/script/cli.rb](lib/oxidized/script/cli.rb) – option parsing
  (Slop 4), host selection (`--group`, `--regex`, `--ostype`, `--nodes`) and
  running commands on each host.
- [lib/oxidized/script/forker.rb](lib/oxidized/script/forker.rb) –
  `Oxidized::Script::Forker`: runs one forked process per host, at most
  `--threads` at a time, and prints each host's output in one piece.
- [lib/oxidized/script/script.rb](lib/oxidized/script/script.rb) –
  `Oxidized::Script`, the library API: resolves a node, connects and runs
  commands.
- [lib/oxidized/script/commands/](lib/oxidized/script/commands/) – CLI
  subcommands (`--list-models`, `--list-nodes`), loaded automatically.
- [lib/oxidized/script/command.rb](lib/oxidized/script/command.rb) – the
  `Command` namespace and its (intentionally empty) `Base` class.

### Relationship to Oxidized

- Device support (models, inputs, sources) lives in the Oxidized repository. A
  fix for how a device is driven belongs upstream in Oxidized, not here.
- This gem uses Oxidized internals that are not a stable API (`Oxidized.mgr`,
  `Oxidized.hooks`, `Oxidized::Config.load`, `Nodes`, `Node`,
  `Config::MODEL_DIR`). When changing how they are used, check the current
  Oxidized source, and keep the code working with the Oxidized versions allowed
  by [oxidized-script.gemspec](oxidized-script.gemspec).

## Environment & common commands

Dependencies are managed with Bundler. Prefix commands with `bundle exec`.

```bash
bundle install

bundle exec rake              # default task: run the test suite (minitest)
bundle exec rubocop           # lint / style (run separately; not part of rake)
bundle exec bin/oxs --help    # run oxs locally
```

`oxs` reads the Oxidized configuration from `~/.config/oxidized/config`. Use
`OXIDIZED_HOME` to point at a different directory.

## IMPORTANT: never run oxs against real devices

`oxs` may log into production network equipment and send commands that can
change device configuration. An agent must **not** run `oxs` (or
`Oxidized::Script`) against real devices unless the user explicitly asks for
that specific run, naming the hosts and the commands.

Safe ways to check behaviour:

- `bundle exec bin/oxs --help`
- `--dryrun` with `--group`, `--regex` or `--ostype`: lists the matching hosts
  without connecting to them.
- `--list-models`.
- Unit tests that stub the Oxidized node and input (see Testing).

`--list-nodes` prints every node's attributes, including credentials. Do not
run it, or paste its output, unless the user has confirmed that this is ok.

## Communication

- Respond to the user in the language they write in.
- **All code, identifiers, comments, commit messages and documentation must be
  in English.**

## Coding conventions

- Target Ruby `>= 3.0` (see [oxidized-script.gemspec](oxidized-script.gemspec)).
  Do not use syntax or stdlib features newer than 3.0.
- Follow RuboCop; the config lives in [.rubocop.yml](.rubocop.yml), with
  existing offenses recorded in [.rubocop_todo.yml](.rubocop_todo.yml). Run
  `bundle exec rubocop` before finishing and fix offenses instead of disabling
  cops, unless a disable is clearly justified. Do not add new entries to
  `.rubocop_todo.yml` to silence offenses in code you wrote.
- Read [.rubocop.yml](.rubocop.yml) before writing code; it sets the project's
  formatting rules and limits (line length, method and block length, string
  style) and you should write code that follows them. When changing it, edit
  the existing entry for a cop rather than adding a second one: a duplicate key
  silently replaces the earlier settings.
- Strings: prefer `"double quotes"`; use `'single quotes'` to signal that string
  interpolation is intentionally not wanted (not enforced by RuboCop).
- Max line length is 120.
- **Comments should be sparse and concise.** Only comment when the code is not
  self-evident. Do not add comments, docstrings, or type annotations to code you
  did not change.
- Keep changes focused and minimal. Do not refactor or "clean up" unrelated code
  as part of an unrelated fix.

## CLI and library changes

- Options are defined with Slop 4 in `CLI#opts_parse`. Always give options a
  long form with dashes (`'--terse'`, not `:terse`); Slop registers a bare
  symbol as a flag without dashes.
- When adding or changing an option, update the `oxs --help` output shown in
  [README.md](README.md).
- `Oxidized::Script.new` and `#cmd` are a public library API (see the README
  example). Keep them backward compatible; unknown option keys raise
  `InvalidOption`.
- In group, regex, ostype and `--nodes` modes `oxs` forks one process per host
  through `Forker`. Anything read once for all hosts (for example a commands
  file or stdin) must be read in the parent before forking.
- In `Forker`, the parent must never block on a single child (no blocking
  reads or waits on one child's pipe or process): that would stop other hosts
  from running in parallel. Children may write their output in any number of
  pieces.

### Adding a subcommand

Subcommands are discovered by `CLI#load_dynamic`: every file in
`lib/oxidized/script/commands/` is required, then every constant in
`Oxidized::Script::Command` except `Base` is inspected and must provide `Name`
and `Description`, which become a `--<Name>` option. Any other constant there
(a helper class or module, a plain value) makes `oxs` fail at startup, so nest
helpers inside the subcommand class or define them outside
`Oxidized::Script::Command`.

A subcommand class must:

- live in `Oxidized::Script::Command` and inherit from `Base`;
- define the constants `Name` (the option name) and `Description`;
- define `self.run(opts)`, which receives `:args`, `:opts`, `:host` and `:cmd`.
  `CLI#initialize` calls `run` before it assigns the host and command, so
  `:host` and `:cmd` are always `nil`; positional arguments stay in `:args`;
- optionally define `self.cmdline(slop, cli)` to register its own options
  (see `ListNodes`).

## Testing conventions

Tests use minitest with its spec syntax (`describe` / `it`) and mocha, as in
Oxidized. `bundle exec rake test` runs `spec/**/*_spec.rb`. Each spec file
starts with `require_relative 'spec_helper'`, which loads minitest, mocha,
SimpleCov and `oxidized/script/cli`.

- Tests must never open a connection to a device. Stub `Oxidized::Script`,
  `Oxidized::Node`, `Oxidized::Nodes`, the model and the input with mocha
  instead. `spec/cli_spec.rb` (`FakeScript`) and `spec/script_spec.rb`
  (`FakeInput`, `FakeModel`, `FakeNode`) have stand-ins to reuse.
- Do not depend on the developer's `~/.config/oxidized`: stub
  `Oxidized::Config.load`, or set up the configuration the test needs (for
  example with a temporary `OXIDIZED_HOME`).
- `CLI#initialize` reads `ARGV` and calls `exit` for `--help`, `--dryrun` and
  subcommands. Replace `ARGV` in `before`/`after` blocks, and handle `exit`
  with `assert_raises(SystemExit)` or by stubbing it.
- In group, regex, ostype and `--nodes` mode the CLI forks one process per
  node. Mocha stubs set before the fork apply in the child, but expectations
  and assertions made in the child are not reported back to the test, and
  output a child writes itself is not captured by `assert_output`.
- Oxidized's own spec helpers (e.g. `MockSsh`) are not shipped in the oxidized
  gem; copy what is needed into `spec/`.

## Dependencies

Development dependency versions follow Oxidized's `oxidized.gemspec`. When
changing one here, check the Oxidized version and keep them aligned.

## Changelog

User-visible changes go in [CHANGELOG.md](CHANGELOG.md) under `[Unreleased]`,
in the `Added`, `Changed` or `Fixed` section, following
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/). End the entry with
the contributor's GitHub handle, e.g. `(@handle)`; ask the user for it rather
than guessing.

## Contribution workflow

- Branch names may be prefixed with the issue number (e.g.
  `1234-short-description`).
- Keep commits small and messages descriptive; they appear in the pull request.
- Before opening a PR: `bundle exec rubocop` and `bundle exec rake test` must
  pass, and the [pull request template](.github/PULL_REQUEST_TEMPLATE.md)
  checklist should be addressed.
