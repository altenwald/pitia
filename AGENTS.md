# Project conventions

- Keep the runtime dependency list empty. The compiler, parser, and TLA+ runtime
  must be native project code; do not depend on Java, SANY, TLC, or Apalache.
- PropEr is allowed only in the test profile/environment. Consumers install it
  in their own projects to execute Pitia properties.
- Follow the PinchPi quality setup: erlfmt, Elvis, xref, Prisma, EUnit, Common
  Test, coverage, ExDoc, and Hex tooling. Keep `rebar3 check` working.
- Keep Erlang and Elixir APIs backed by the same implementation. Test both.
- Write code, comments, documentation, diagnostics, and commit messages in English.
- Use the MIT license. Preserve legally required third-party notices if code is
  ever reused, and verify license compatibility first; otherwise implement it
  independently. Do not add assistant attribution or co-author trailers.
- Never silently reinterpret unsupported TLA+ semantics. Reject unsupported
  syntax with a useful source diagnostic and document the supported subset.
- Keep specification identifiers as binaries, not dynamically allocated atoms.
- Ensure each test execution and shrinking attempt has an isolated adapter
  instance with reliable cleanup.
- Maintain the README style of the other Altenwald projects, with the logo,
  practical usage, requirements, verification commands, scope, and MIT license.
