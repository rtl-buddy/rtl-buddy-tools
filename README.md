# RTL Buddy tools

RTL Buddy (`rb`) calls external programs to simulate, synthesize and verify RTL. This repository pins a set of those tools and provides build recipes for macOS and Linux. The Linux recipes have been tested with the pinned versions on Rocky Linux 8.10.

You can use the recipes to reproduce that toolchain or as a reference when building your own. For example, the [Makefile](Makefile) shows how to compile the SystemVerilog plugin against the Yosys installation that will load it. For the tools and version ranges each workflow supports, see the [RTL Buddy installation guide](https://rtl-buddy.github.io/rtl_buddy/latest/install/#external-tools-by-feature).

## What gets built, and why these refs

| Workflow | Make command | Selected versions or forks | Purpose |
| --- | --- | --- | --- |
| Simulation | `make verilator` | [Verilator 5.054 with the RTL Buddy patch](https://github.com/rtl-buddy/verilator/tree/553d2587fcc12be351913c881d094a07cef03d84) | The patch locates Homebrew’s lz4 when building models with FST waveform tracing on macOS. If your workflow does not use FST tracing on macOS, you can use [upstream Verilator 5.054](https://github.com/verilator/verilator/tree/v5.054). |
| Synthesis and formal verification | `make yosys yosys-slang` | [Yosys 0.71](https://github.com/rtl-buddy/yosys/tree/9ae0f1c7c628414cdbe654bd1c0e60d6bc9fe1f0) and [yosys-slang](https://github.com/rtl-buddy/yosys-slang/tree/405576514b26d3636489700f1f6d63b3ce2e4fb2), both RTL Buddy forks | Yosys with SystemVerilog parsing and counterexample conversion fixes. Its Slang plugin reads assertion sequences and accepts the options used by `rb synth`. |
| Formal proofs | `make sby yices boolector` | [SBY 0.66](https://github.com/YosysHQ/sby/tree/f57802a16613f013e84e024df50fc3f0ea74f88b), [Yices 2.8.0](https://github.com/SRI-CSL/yices2/tree/1fbee54ad4620893f40836a50d74f91d4bf58bb4), [Boolector 3.2.4](https://github.com/Boolector/boolector/tree/393cdfba3735d334bb4e6525500b8a0280dd41e6), Z3 from z3-solver 5.1.0.0 | Runs solver-backed proofs on the design prepared by Yosys. Build Yosys for the proof engines. |
| Language and waveform tools | `make verible veridian surfer` | [Verible v0.0-4148-g1ea007ec](https://github.com/chipsalliance/verible/tree/1ea007ec87b468595f95b40d095d09551b058b40) and the RTL Buddy forks of [Veridian](https://github.com/rtl-buddy/veridian/tree/342c1798973709c717040504f3b8dfbe7b5c0aba) and [Surfer](https://github.com/rtl-buddy/surfer/tree/e379efc4935c91139694e552d427327375f35f36) | Verible for lint and parsing, Veridian for editor diagnostics, and Surfer for waveforms. The Surfer fork lets RTL Buddy select a scope and query signal values in the viewer. |
| Physical design | `make openroad` | [OpenROAD 26Q2+911](https://github.com/The-OpenROAD-Project/OpenROAD/tree/731f8ff5a4804791a895fe594e482136fb2101bb) | OpenROAD for placement, routing and power analysis. |
| Physical sign-off | `make signoff` | KLayout 0.30.13, [Magic 8.3.706](https://github.com/RTimothyEdwards/magic/tree/1d42dfcdf6cd91df7a59198477324c2ca78ba439), [Netgen 1.5.331](https://github.com/RTimothyEdwards/netgen/tree/710033877b72d7a58180eb3bb42fd9a132b08d0f) | KLayout, Magic and Netgen at the versions selected by LibreLane's pinned nix-eda toolchain. |
| Xilinx 7-series FPGA | `make openxc7` | [nextpnr-xilinx](https://github.com/openXC7/nextpnr-xilinx/tree/f681eb3aa519f6ed41670dd8a4b39f87e9fb5498), [prjxray](https://github.com/openXC7/prjxray/tree/ce065d470ea9547bba97b9df4476a0148e728c95), [prjxray-db 0.8.2](https://github.com/openXC7/prjxray-db/tree/77938473cd853c58ca2946898a2bc3d14afc4797) | nextpnr-xilinx, Project X-Ray and a chip database for the selected part. The FPGA flow also uses Yosys for synthesis. |

Run `git submodule status --cached` to list the exact tool commits for your checkout. The source repositories are in [.gitmodules](.gitmodules). The [Makefile](Makefile) pins KLayout's release archive and the Z3 Python wheel.

## Install

Install `rb` itself in your project with `uv add rtl_buddy`. Clone this repository into the directory where the tools will run. Some binaries and Python launchers embed the checkout's absolute path.

```sh
git clone --recursive https://github.com/rtl-buddy/rtl-buddy-tools.git
cd rtl-buddy-tools
```

### macOS

Install the Xcode Command Line Tools and Homebrew. Install Rust with [rustup](https://rustup.rs/) for Surfer and Veridian. From the checkout, install the build dependencies and load the tool environment in zsh.

```zsh
brew install bison flex cmake llvm boost eigen spdlog or-tools tcl-tk@8 swig \
    gtkwave graphviz lcov icarus-verilog gmp gperf autoconf pkgconf uv make bazelisk lz4
source ./env-macos.zsh
```

For OpenROAD, install its dependencies once.

```zsh
(cd OpenROAD && ./etc/DependencyInstaller.sh -prefix "$HOME/.local")
```

For physical sign-off, also install the KLayout build dependencies and GNU sed.

```zsh
brew install qt@5 ruby python@3.11 gnu-sed
```

### Linux

Provide GCC 12 or newer, CMake 3.28 or newer, GNU Make, uv and the zlib and libffi development packages. Install Rust with [rustup](https://rustup.rs/) for Surfer and Veridian. KLayout also needs the Qt 5 development package (`qt5-qtbase-devel` on Rocky). Install Graphviz or GTKWave from the system when your workflow uses them.

If your compiler or runtime libraries come from site modules, copy [site-env.sh.example](site-env.sh.example) to `site-env.sh` and adjust its paths for your host. The Linux environment script reads that file in both interactive shells and CI. Run the following in Bash. The prerequisite installer builds missing dependencies under `~/.local` by default.

```bash
source ./env-linux.sh
./install-prereqs-linux.sh
```

For OpenROAD, install its dependencies once.

```bash
(cd OpenROAD && ./etc/DependencyInstaller.sh -common -prefix "$HOME/.local")
```

### Build and verify

Run the Make targets for your workflow, or run `make all` for the default toolchain. Physical sign-off and openXC7 each have a separate target. For example, to build the simulator and check that your RTL Buddy project can find it, start in the tools checkout.

```sh
make verilator
command -v verilator
verilator --version
```

In your RTL Buddy project, run `uv run rb tool-check` in the same shell. Check the reported path as well as the version. In a new shell or CI job, source the checkout's environment script before running `rb`. It adds `bin/` to the search path, clears `VERILATOR_ROOT` and sets `RTL_BUDDY_SLANG_PLUGIN`. For a project that sets the plugin path separately, `rb` 6.11.0 and later also read that variable from the project's local `.rtl-buddy/.env`. An explicit `plugin-path` in the project configuration takes precedence.

### Physical sign-off and FPGA builds

`make signoff` builds the three sign-off tools. Run Magic with `magic -dnull -noconsole` and Netgen with `netgen -batch` for their Tcl batch interfaces. KLayout selects Qt's offscreen platform when there is no display. Its Ruby interpreter supports the GF180MCU design-rule deck.

`make openxc7` builds the chip database for the Arty A7-35. To build for another supported part, use its full part number, for example `make openxc7 CHIP_PART=xc7a100tcsg324-1`. The environment script sets `CHIPDB` to the directory of per-part databases and `PRJXRAY_DB_DIR` to the Project X-Ray database used for bitstream generation.
