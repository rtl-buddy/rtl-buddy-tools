# Working on RTL Buddy tools

Use the [README](README.md) to set up a checkout. Keep host-specific settings in the untracked `site-env.sh` and leave users' local shell scripts in place. Commit source pins, build recipes and portable launchers. Keep installed tools, virtual environments and generated launchers out of Git.

## Change a tool revision

Check RTL Buddy's workflow documentation for the source and branch it expects. If a feature moves from a fork to upstream, update the owning RTL Buddy documentation first. Record the new submodule commit and its required recipe or documentation changes in one commit. Name the validation performed in the commit body. [RTL Buddy installation guide](https://rtl-buddy.github.io/rtl_buddy/latest/install/)

- **Yosys and yosys-slang.** Base the plugin fork on the `frontends/slang/lib` revision in the selected Yosys tree. Reapply the fork's assertion and parameter-probing support when that base moves. Run `make yosys yosys-slang` after changing Yosys so the plugin links against the installed Yosys ABI.
- **Verible.** Select a release tag with a Linux static archive. The Linux recipe downloads that archive. The macOS recipe builds the same tag with the Bazel version used by Verible's CI. Build on both platforms when changing the pin.
- **Yices.** Compare the `Revision:` line from `yices-smt2 --version` with the pin. Commits can share a version number. Time the same slow k-induction proof with both revisions and compare proof completion.
- **OpenROAD.** Exercise static and dynamic power analysis as well as place-and-route on a candidate commit.
- **KLayout, Magic and Netgen.** Select the versions in the nix-eda revision pinned by LibreLane. Preserve batch Tcl support for Magic and Netgen. KLayout needs Ruby 3 or newer for the GF180MCU decks.

## Change a build recipe

Limit platform-specific edits to that platform's recipe. Preserve the following dependencies when changing how tools are built or launched.

- **OpenROAD on macOS.** Keep the command-line build independent of Qt. Use Homebrew Bison and pair Homebrew Flex with its own headers. Preserve the Boost stacktrace definition and the linker paths used by CMake's test binaries.
- **Linux builds.** Keep CMake's `gmake` compatible with the invoking Make's jobserver. Scope Yosys's pkg-config lookup so it finds Tcl and readline from the chosen prefix and the system zlib. Build Boolector with shared libraries on hosts without static glibc. OpenROAD needs matching Boost headers and libraries and linker paths for locally installed dependencies.
- **SBY and counterexample conversion.** Launch SBY through its installed path so it finds its Python modules. Pass its release version when installing from a submodule. Run `yosys-witness` with the SBY environment's Python, which supplies Click. Keep that private interpreter off the user's search path.
- **Installed paths.** Yosys locates its data relative to its binary. Use a link when exposing it from `bin/`. Install Verilator with its final prefix and clear any inherited `VERILATOR_ROOT`. If a Linux checkout moves, recreate the SBY environment, rebuild Yosys from a fresh build directory, rebuild its plugin and reinstall Verilator. Regenerate consumer Verilator build directories that reference the old prefix.
- **Sign-off tools.** Keep Netgen's link environment clear of `LD_RUN_PATH`. Its makefiles use the same name for a linker flag. Keep the Magic launcher pointed at the technology files for its own installation.

## Validate a pin change

Use an RTL Buddy project such as the [project template](https://github.com/rtl-buddy/rtl-buddy-project-template). Run the same project revision and inputs against the existing and candidate tools. Source each checkout's environment and use `rb tool-check` to confirm which binaries the project resolves. Install the project's PDK before running technology-mapped or physical flows.

| Check | What to compare |
| --- | --- |
| Simulation and waveforms | Compile and run a Verilator test. Exercise FST tracing on macOS and check scope selection and signal values in Surfer with `rb wave`. |
| Synthesis and CDC | Run the synthesis regression, including generic and technology-mapped synthesis and the Slang frontend. Compare CDC findings with the baseline. |
| Formal verification | Run a passing proof and a failing ABC proof. Check that the failing proof produces a counterexample trace. |
| Physical design | Run place-and-route and both static and dynamic power analysis on the same design. |
| Source tools | Run `rb hier` on the project and exercise the affected lint or editor operation. |

For a sign-off pin, run Magic DRC and extraction on a gf180mcuD standard cell. Use Netgen to compare the extracted circuit with the cell's reference netlist, and run the PDK's `gf180mcu.drc` deck with KLayout. For an openXC7 change, generate a bitstream for the selected part to exercise synthesis, routing and Project X-Ray together.
