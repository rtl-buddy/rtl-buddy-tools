# AGENTS.md — rtl-buddy tools installer repo

Guidance for AI agents (and humans) working in this repository.

## What this repo is

A macOS + Linux "installer" superproject for the external EDA tools that
[rtl_buddy](https://github.com/rtl-buddy/rtl_buddy) shells out to. It exists so
tool builds live in ONE place with pinned, validated refs — not scattered
across per-user workspaces. It is consumed two ways:

1. `bin/` on `PATH` — `source env-macos.zsh` / `source env-linux.sh`
   per OS (macOS alternative: `/usr/local/bin` symlinks into `bin/`).
2. The yosys-slang plugin location via the `RTL_BUDDY_SLANG_PLUGIN`
   environment variable (rtl_buddy >= 6.11.0 reads it whenever a
   project selects `frontend: slang` without a `plugin-path`). Both env
   scripts export it pointing at `yosys-slang/build/slang.so`. For
   shells that didn't source an env script, a consumer project can set
   it in its gitignored `.rtl-buddy/.env` at the project root
   (`KEY=VALUE`; rb loads it automatically; process env wins). Do NOT
   hard-code `plugin-path` in consumer project configs — that is the
   retired per-machine-edit convention; an explicit `plugin-path` is
   only for deliberately overriding the environment.

## Layout

```
Makefile                  # the build recipe per tool — the source of truth
                          #   (recipes branch on `uname -s`: Darwin / Linux)
bin/                      # committed relative symlinks to every built binary
<submodules>              # yosys, yosys-slang, verilator, surfer, sby, verible, OpenROAD, veridian
                          #   + OPTIONAL sign-off: magic, netgen (KLayout: release tarball)
                          #   + OPTIONAL openXC7: nextpnr-xilinx, prjxray, prjxray-db
tools/                    # gitignored install prefix (verilator, sby, verible, magic, netgen,
                          #   klayout, openXC7 chipdb)
                          #   + tools/src: cached verible and KLayout release tarballs
sby-venv/                 # gitignored python venv for the sby and yosys-witness launchers
openxc7-venv/             # gitignored python venv (prjxray reqs) for fasm2frames
install-prereqs-linux.sh  # Linux: user-space deps brew provides on macOS (-> ~/.local)
env-macos.zsh             # macOS: PATH setup + VERILATOR_ROOT unset + RTL_BUDDY_SLANG_PLUGIN export
env-linux.sh              # Linux: same, plus sources site-env.sh
```

Untracked `*.zsh` scripts and `site-env.sh` at the top level are user-local
(machine-specific symlink/PATH management). Leave them untracked; do not
commit, generalize, or delete them.

## Ground rules

1. **Pins are deliberate.** Three submodules intentionally point at
   `rtl-buddy/*` forks, NOT upstream (yosys, yosys-slang, surfer). The
   rationale lives in README.md and in rtl_buddy's own docs
   (`docs/concepts/synthesis.md`, `docs/concepts/fpv.md`, `docs/install.md`).
   Do not "upgrade" them to upstream releases without re-running the
   validation below — stock upstream is known to break rtl_buddy flows
   (yosys v0.66: `Only PACKED supported`; mainline surfer: missing WCP
   commands; upstream yosys-slang / yosys's built-in `sv-elab`: "unsupported
   SVA feature" on sequences, `|=>` and, in some contexts, `|->`).
2. **rtl_buddy docs are the authority** for which repo/branch each tool comes
   from. When a fork's reason disappears upstream (e.g. #317 merges), the
   docs flip first; follow them, re-validate, then move the pin here.
3. **yosys and yosys-slang move together.** The plugin links against the
   yosys ABI — after changing the yosys pin or rebuilding yosys, always
   `make yosys-slang` (the target always rebuilds the plugin from scratch).
   The yosys-slang fork branch is based on the exact `sv-elab` revision the
   yosys pin builds in (`frontends/slang/lib` in the yosys tree); when the
   yosys pin moves, rebase the fork's commits onto the new revision.
4. **The OpenROAD cmake flags are all load-bearing on macOS.** Known failure
   modes if removed:
   - no `CMAKE_DISABLE_FIND_PACKAGE_Qt5` → broken brew Qt5 plugin refs abort configure
   - system `/usr/bin/bison` (2.3) picked up → `def.y syntax error`
   - Apple `/usr/bin/flex` + brew FlexLexer.h → `LexerInput does not match any
     declaration` (size_t vs int); use the brew flex *pair* (binary + header)
   - no `BOOST_STACKTRACE_GNU_SOURCE_NOT_REQUIRED` → `_Unwind_Backtrace` error
   - no explicit `-L` linker dirs → `ld: library 'zstd' not found` in test bins
5. **Don't pin OpenROAD to a bare quarterly tag without testing `rb power`.**
   The `26Q2` tag built fine but crashed power analysis; the pinned commit is
   the validated one.
6. **sby quirks:** the launcher must be invoked through its real path (bin/sby
   is an exec wrapper, not a symlink) and the Makefile passes
   `YOSYS_RELEASE_VERSION` explicitly because `git describe` inside sby's own
   Makefile resolves empty under an absorbed submodule gitdir.
   bin/yosys-witness is an exec wrapper too: it runs the yosys-installed
   script on `sby-venv`'s python, because the script needs click and the
   installed shebang is `/usr/bin/env python3`. sby calls it to convert an
   `abc`/aiger counterexample, so without click a failing proof reports
   ERROR ("Could not determine aigsmt status") instead of FAIL with a
   trace; passing proofs never call it. Don't turn it back into a
   symlink, and don't put `sby-venv/bin` on PATH (its python3 would shadow
   the user's).
7. **verible is an upstream release pin, consumed two ways.** The submodule
   points at a chipsalliance/verible RELEASE tag and both OS recipes derive
   the version from that one pin (`git describe`): macOS builds from source
   with bazel (bazelisk + `USE_BAZEL_VERSION` pinning the bazel verible's
   own CI uses — the tree has no `.bazelversion`), Linux downloads the
   official prebuilt linux-static tarball for the same tag (site machines
   like exptw have no bazel and no root). Bumping the pin therefore means:
   move the submodule to another *release* tag (a bare master commit has no
   release assets → the Linux recipe 404s), `make verible` on each OS,
   re-validate.
8. **macOS and Linux recipes coexist; don't cross-contaminate.** The
   Makefile branches on `uname -s` — when touching one OS's recipe, leave
   the other branch byte-identical (the Darwin recipe is the original,
   validated one). Linux-only failure modes the recipe flags guard against
   (validated on Rocky 8.10, no root):
   - system bison 3.0.4 → yosys `require bison 3.6`; verilator man pages
     also need `help2man` (both via install-prereqs-linux.sh → ~/.local)
   - system `gmake` 4.2.1 picked up by cmake → `invalid --jobserver-auth
     string 'fifo:...'` under make ≥ 4.4 (the prereq script aliases gmake)
   - no readline/Tcl headers without the devel packages → the prereq
     script builds both into ~/.local; yosys's CMake finds them through
     pkg-config with `PKG_CONFIG_LIBDIR` pinned (a stray `.pc` elsewhere in
     ~/.local can otherwise shadow zlib) and links them by RUNPATH
   - Boolector links its binaries `-static` unless built `--shared`, and
     glibc hosts rarely ship `libc.a` → `cannot find -lc`
   - or-tools' bundled Boost-1.87 cmake configs shadow the installer-built
     1.89 → pin `Boost_DIR`; bare `-lyaml-cpp` test links need explicit
     `-L ~/.local/lib{,64}`
   - site modules export `VERILATOR_ROOT` → must be unset to build AND run
     (env-linux.sh does this)
9. **Moving a Linux checkout re-embeds paths.** `tools/bin/sby` (venv
   shebang) and the verilator install (configure-time prefix) hardcode the
   absolute repo path, as does the yosys install (`yosys-config`, and the
   plugin built against it): after a move, `rm -rf sby-venv && make sby`,
   `rm -rf yosys/build && make yosys yosys-slang` and `make verilator`, and delete stale verilator `obj_dir*` caches in
   consuming projects (their generated makefiles point at the old prefix).
   Prefer the canonical physical path (not a symlinked `$HOME` view) so
   embedded paths work for every user of a shared checkout.
10. **Commit style:** a pin bump is one commit containing the submodule pointer,
   any Makefile/README/AGENTS.md updates it forces, and a body that names the
   validation performed. Never commit `tools/`, `sby-venv/`, or build outputs.
11. **yices is pinned to a release (`yices-2.8.0`), chosen by measurement.**
    Solver revisions change which k-induction proofs close at all: the
    `yices-2.7.0` tag and 2.6.x do not close proofs that 2.8.0 closes in
    minutes. Before moving the pin, time a known slow k-induction proof on the
    old and new revision, side by side. Builds of different commits can report
    the same version number, so compare `yices-smt2 --version`'s `Revision:`
    line when checking an install.

12. **The sign-off tools (KLayout, Magic, Netgen) follow LibreLane.** Their
    versions are the ones fossi-foundation/nix-eda builds at the revision
    LibreLane pins, so `rb signoff` and LibreLane-based prechecks run the
    same tools; move them together with that pin. Magic and Netgen are batch
    builds (Tcl, no Tk/X11): their launchers need `-dnull -noconsole`
    (magic) and `-batch` or `-noconsole` (netgen). KLayout must embed Ruby
    >= 3.0: the gf180mcu DRC deck uses endless method definitions, so a
    KLayout on Ruby 2.x (the CentOS 8 RPM, macOS system-Ruby bundles) fails
    with a SyntaxError before checking anything. Netgen's link fails when
    `LD_RUN_PATH` is in the environment (its defs.mak reuses the name for a
    `-Wl,-rpath` flag), so the recipe unsets it. Validate a change with the
    PDK checks in README.md's Validation section.

## Validation procedure (run before committing any pin change)

With this repo's `bin/` first on `PATH`, in an rtl_buddy project checkout
(rtl-buddy-project-template or similar):

```sh
rb tool-check                      # everything resolves + versions parse
rb test            # (verif suite)  verilator compile + sim
rb synth-regression                # yosys generic synth
rb synth   # a tech-mapped + a frontend:slang entry (needs PDK download + slang.so)
rb cdc                             # yosys-backed CDC lint — compare counts to baseline
rb fpv                             # sby + solver, expect proved
rb pnr -l 1000 && rb power -l 1000 # OpenROAD place&route + power (static/dynamic)
rb hier                            # verible + rtl-buddy-view
```

A result is a regression only if it differs from the same command run on the
previously pinned tools. Pre-existing failures (missing PDK before download,
project-local stale paths, `power postpnr`) are not.

## Gotchas inherited from the consolidation

- rtl_buddy projects commonly resolve `plugin_path: "../yosys-slang/build/slang.so"`
  against the *project root* — i.e. they expect a workspace-sibling
  `yosys-slang`. When consolidating a workspace, leave a symlink
  `<workspace>/yosys-slang -> <this repo>/yosys-slang`.
- yosys is installed into `tools/` and resolves its share dir from the
  binary's location — symlinking the binary is fine; copying it is not.
- `verilator` must be `./configure --prefix=<this repo>/tools && make install`;
  the wrapper hardcodes configure-time paths, so symlinking an uninstalled
  in-tree build breaks data-file resolution.
