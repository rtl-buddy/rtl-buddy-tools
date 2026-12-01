# Consolidated builds of the EDA tools rtl_buddy depends on (macOS + Linux).
# Each tool is a git submodule pinned at a validated ref, with three
# documented fork pins (per rtl_buddy docs — see README.md):
#   - yosys: rtl-buddy/yosys `rtl-buddy-0.71` branch (docs/concepts/synthesis.md) —
#     stock upstream rejects the unpacked structs / specific package imports
#     that rtl_buddy designs use.
#   - yosys-slang: rtl-buddy/yosys-slang `rtl-buddy-sv-elab` branch — the
#     sv-elab revision Yosys 0.71 builds in, plus SVA sequences / `|=>` and
#     --ignore-unknown-modules (docs/concepts/fpv.md).
#   - surfer: rtl-buddy/surfer `rtl-buddy` branch — mainline lacks the WCP
#     extensions (set_scope, query_variable_values, time_unit) that
#     `rb wave` / the hub bridge rely on (docs/install.md, docs/concepts/wave.md).
#
# Usage:
#   make all            # build everything (OpenROAD is hours)
#   make yosys verilator surfer ...   # individual tools
#
# Outputs land in each submodule's build dir; `bin/` holds relative
# symlinks to every binary — put bin/ on PATH (or symlink from
# /usr/local/bin).
#
# OS support: recipes branch on `uname -s` — Darwin keeps the original
# brew/clang recipe; Linux (validated on Rocky 8.10) builds with the
# default gcc toolchain (>= 12 required) and expects the prerequisites
# from install-prereqs-linux.sh under ~/.local plus rustup in ~/.cargo.

UNAME := $(shell uname -s)
ROOT  := $(CURDIR)
JOBS  ?= 8

ifeq ($(UNAME),Darwin)
SHELL := /bin/zsh
BREW  ?= $(shell brew --prefix)
# verilator's src/Makefile_obj relies on .SECONDARY/intermediate semantics
# that Apple's GNU make 3.81 gets wrong: with VL_VLCOV=1 the only
# prerequisite (VlcMain.o) is implicit-rule-only, 3.81 treats the missing
# intermediate as "already up to date" and verilator_coverage_bin_dbg is
# silently never linked (surfaces later as installbin Error 71). Use brew's
# GNU make 4.x for the verilator tree (brew install make).
VMAKE ?= $(BREW)/opt/make/libexec/gnubin/make
else
SHELL := /bin/bash
VMAKE ?= $(MAKE)
endif

.PHONY: all yosys yosys-slang yices boolector verilator surfer veridian sby verible openroad \
        signoff klayout magic netgen \
        openxc7 openxc7-boost openxc7-nextpnr openxc7-prjxray openxc7-chipdb

all: yosys yosys-slang yices boolector verilator surfer veridian sby verible openroad

# `openxc7` (the open FPGA toolchain — nextpnr-xilinx + prjxray + a
# per-part nextpnr chipdb) is OPTIONAL and intentionally NOT part of `all`:
# `make` / `make all` never build it. Build it on demand with `make
# openxc7`. See the openXC7 section near the end of this file.
#
# `signoff` (KLayout, Magic, Netgen) is OPTIONAL too and not part of `all`;
# see the sign-off section below.

# yosys >= 0.67 builds with CMake only. Installed into tools/ (bin/, share/yosys/)
# so yosys-config reports real include/data dirs and yosys-smtbmc finds its
# python3 modules. Yosys 0.71 also builds yosys-slang in (as `sv-elab`); the
# rtl-buddy plugin below overrides it when loaded.
ifeq ($(UNAME),Darwin)
# yosys's CMake adds every Homebrew Cellar package to its search path itself
# (cmake/UseHomebrew.cmake): bison, flex, readline, tcl-tk, libffi. It finds
# readline, Tcl and libffi only through pkg-config (brew pkgconf) and builds
# without them, silently, when pkg-config is missing. PKG_CONFIG_PATH pins Tcl
# to tcl-tk@8: an unversioned brew tcl-tk (9.x) must not be picked up. The
# last step fails the recipe if the installed yosys has no Tcl.
yosys:
	PKG_CONFIG_PATH="$(BREW)/opt/tcl-tk@8/lib/pkgconfig" \
	$(BREW)/bin/cmake -S yosys -B yosys/build -DCMAKE_BUILD_TYPE=Release \
		-DCMAKE_INSTALL_PREFIX=$(ROOT)/tools -DYOSYS_ENABLE_UNIT_TESTS=OFF
	$(BREW)/bin/cmake --build yosys/build -j$(JOBS)
	$(BREW)/bin/cmake --install yosys/build
	printf 'puts "yosys tcl [info patchlevel]"\n' > yosys/build/tcl-check.tcl
	tools/bin/yosys -q -c yosys/build/tcl-check.tcl
else
# bison >= 3.6, flex, readline and Tcl come from install-prereqs-linux.sh in
# ~/.local (Rocky 8 ships bison 3.0.4 and no readline/Tcl headers).
# PKG_CONFIG_LIBDIR: ~/.local/lib, then pkg-config's own system dirs (which
# include the multiarch dir on Debian/Ubuntu), so a stray .pc elsewhere in
# ~/.local/share/pkgconfig or on PKG_CONFIG_PATH cannot hijack zlib & co.
SYS_PC := $(shell pkg-config --variable pc_path pkg-config 2>/dev/null)
yosys:
	PATH="$(HOME)/.local/bin:$$PATH" \
	PKG_CONFIG_LIBDIR="$(HOME)/.local/lib/pkgconfig:$(SYS_PC)" \
		cmake -S yosys -B yosys/build -DCMAKE_BUILD_TYPE=Release \
		-DCMAKE_INSTALL_PREFIX=$(ROOT)/tools -DYOSYS_ENABLE_UNIT_TESTS=OFF \
		-DPKG_CONFIG_USE_CMAKE_PREFIX_PATH=OFF \
		-DCMAKE_INSTALL_RPATH="$(HOME)/.local/lib;$(HOME)/.local/lib64"
	cmake --build yosys/build -j$(JOBS)
	cmake --install yosys/build
endif

# Needs yosys installed first: built against tools/bin/yosys-config. Rebuilt
# from scratch every time — the plugin links against the yosys ABI. When this
# run also builds yosys (`make all`, `make yosys yosys-slang`), yosys finishes
# first, also under -j; `make yosys-slang` alone does not rebuild yosys.
YOSYS_FIRST := $(if $(filter all yosys,$(or $(MAKECMDGOALS),all)),yosys)
yosys-slang: $(YOSYS_FIRST)
ifeq ($(UNAME),Darwin)
yosys-slang:
	rm -rf yosys-slang/build
	$(BREW)/bin/cmake -S yosys-slang -B yosys-slang/build -DCMAKE_BUILD_TYPE=Release \
		-DYOSYS_CONFIG=$(ROOT)/tools/bin/yosys-config
	$(BREW)/bin/cmake --build yosys-slang/build -j$(JOBS)
else
yosys-slang:
	rm -rf yosys-slang/build
	cmake -S yosys-slang -B yosys-slang/build -DCMAKE_BUILD_TYPE=Release \
		-DYOSYS_CONFIG=$(ROOT)/tools/bin/yosys-config
	cmake --build yosys-slang/build -j$(JOBS)
endif

# Yices 2 (sby `smtbmc yices`, the default solver): the yices-2.8.0 release.
# Pick the solver revision by measurement: the yices-2.7.0 tag (2025-07) and
# 2.6.x fail to close k-induction proofs that 2.8.0 closes in minutes. GMP is linked statically
# (--with-static-gmp) so the binaries carry no libgmp dependency; Linux builds
# a fat (runtime CPU dispatch) GMP here, since distro hosts often lack gmp.h.
# Check a build with `yices-smt2 --version`: the Revision line, not the number.
GMP_VER := 6.3.0
GMP_SHA := a3c2b80201b89e68616f4ad30bc66aee4927c3ce50e33929ca819d5c43538898
ifeq ($(UNAME),Darwin)
# configure also runs a plain AC_CHECK_LIB(gmp) and the regular `install`
# links -lgmp, so LDFLAGS points at a dir holding only brew's libgmp.a: with
# brew's lib dir instead, the binaries would link libgmp.dylib.
yices:
	mkdir -p yices2/deps/lib && ln -sf $(BREW)/opt/gmp/lib/libgmp.a yices2/deps/lib/libgmp.a
	cd yices2 && PATH="$(BREW)/bin:$$PATH" autoconf && PATH="$(BREW)/bin:$$PATH" ./configure \
		--prefix=$(ROOT)/tools \
		--with-static-gmp=$(BREW)/opt/gmp/lib/libgmp.a \
		--with-static-gmp-include-dir=$(BREW)/opt/gmp/include \
		CPPFLAGS=-I$(BREW)/opt/gmp/include LDFLAGS=-L$(ROOT)/yices2/deps/lib
	PATH="$(BREW)/bin:$$PATH" $(MAKE) -C yices2 -j$(JOBS)
	PATH="$(BREW)/bin:$$PATH" $(MAKE) -C yices2 install
else
yices:
	test -f yices2/deps/lib/libgmp.a || ( mkdir -p yices2/deps/src && cd yices2/deps/src \
		&& curl -fsSLO https://ftp.gnu.org/gnu/gmp/gmp-$(GMP_VER).tar.xz \
		&& echo "$(GMP_SHA)  gmp-$(GMP_VER).tar.xz" | sha256sum -c --quiet - \
		&& tar xf gmp-$(GMP_VER).tar.xz && cd gmp-$(GMP_VER) \
		&& ./configure -q --prefix=$(ROOT)/yices2/deps --enable-fat --disable-shared --with-pic \
		&& $(MAKE) -j$(JOBS) && $(MAKE) install )
	cd yices2 && PATH="$(HOME)/.local/bin:$$PATH" autoconf && PATH="$(HOME)/.local/bin:$$PATH" ./configure \
		--prefix=$(ROOT)/tools \
		--with-static-gmp=$(ROOT)/yices2/deps/lib/libgmp.a \
		--with-static-gmp-include-dir=$(ROOT)/yices2/deps/include \
		CPPFLAGS=-I$(ROOT)/yices2/deps/include LDFLAGS=-L$(ROOT)/yices2/deps/lib
	PATH="$(HOME)/.local/bin:$$PATH" $(MAKE) -C yices2 -j$(JOBS)
	$(MAKE) -C yices2 install
endif
	tools/bin/yices-smt2 --version

# Boolector 3.2.4 (sby `smtbmc boolector`; some cover/BMC tasks are much faster
# on it than on yices). Lingeling, CaDiCaL and btor2tools are fetched by
# Boolector's own contrib scripts at the commits it pins. CMake 4 refuses
# their old cmake_minimum_required without CMAKE_POLICY_VERSION_MINIMUM.
# Linux: --shared, because the default links the binaries -static and glibc
# hosts rarely have libc.a; the binary finds libboolector.so by RUNPATH.
# macOS never links -static, so the default static library is used.
BTOR_ENV := NPROC=$(JOBS) CMAKE_POLICY_VERSION_MINIMUM=3.5
ifeq ($(UNAME),Darwin)
boolector:
	cd boolector && rm -rf deps build && PATH="$(BREW)/bin:$$PATH" $(BTOR_ENV) sh -c '\
		./contrib/setup-lingeling.sh && ./contrib/setup-cadical.sh && ./contrib/setup-btor2tools.sh \
		&& ./configure.sh --prefix $(ROOT)/tools'
	PATH="$(BREW)/bin:$$PATH" $(MAKE) -C boolector/build -j$(JOBS) install
else
# The contrib scripts take their -j from `nproc` (setup-utils.sh overwrites
# NPROC), so a bash function stands in for it to keep them to JOBS.
boolector:
	cd boolector && rm -rf deps build && $(BTOR_ENV) bash -c '\
		nproc() { echo $(JOBS); }; export -f nproc; \
		./contrib/setup-lingeling.sh && ./contrib/setup-cadical.sh && ./contrib/setup-btor2tools.sh \
		&& CMAKE_OPTS="-DCMAKE_INSTALL_RPATH=\$$ORIGIN/../lib64;\$$ORIGIN/../lib" ./configure.sh --shared --prefix $(ROOT)/tools'
	$(MAKE) -C boolector/build -j$(JOBS) install
endif
	tools/bin/boolector --version

# env -u VERILATOR_ROOT: site environments (module load verilator) export a
# foreign VERILATOR_ROOT which configure would otherwise embed as DEFENV.
verilator:
	cd verilator && autoconf && env -u VERILATOR_ROOT \
		PATH="$(HOME)/.local/bin:$$PATH" ./configure --prefix=$(ROOT)/tools
	env -u VERILATOR_ROOT PATH="$(HOME)/.local/bin:$$PATH" \
		$(VMAKE) -C verilator -j$(JOBS)
	env -u VERILATOR_ROOT $(VMAKE) -C verilator install

surfer:
	cd surfer && PATH="$(HOME)/.cargo/bin:$$PATH" \
		cargo build --release --bin surfer --bin surver

veridian:
	cd veridian && PATH="$(HOME)/.cargo/bin:$$PATH" cargo build --release

# bin/sby is an exec wrapper (not a symlink) so sby resolves its real
# ../share/yosys/python3; the venv shebang keeps it off the system python.
#
# SBY_PYTHON: build sby's venv on the same uv-managed CPython that rtl_buddy
# (`rb`) runs on, instead of whatever python3 the ambient site module happens
# to provide. uv's standalone python carries an $ORIGIN/../lib rpath, so the
# resulting sby binary resolves libpython on its own — no python-module
# LD_LIBRARY_PATH entry in site-env.sh needed. Override e.g. SBY_PYTHON=3.12.
# (Requires uv on PATH at build time — already a runtime prerequisite of rb.)
#
# z3 comes from the same venv (the z3-solver wheel ships the `z3` binary;
# bin/z3 links to it), so macOS and Linux run one pinned z3 instead of brew's
# or a distro's.
SBY_PYTHON ?= 3.11
sby:
	test -d sby-venv || uv venv --python $(SBY_PYTHON) --seed sby-venv
	./sby-venv/bin/pip install --quiet click==8.5.0 z3-solver==5.1.0.0
	$(MAKE) -C sby install PREFIX=$(ROOT)/tools \
		YOSYS_RELEASE_VERSION="SBY $$(git -C sby describe --tags)"
ifeq ($(UNAME),Darwin)
	sed -i '' '1s|^#!/usr/bin/env python3$$|#!$(ROOT)/sby-venv/bin/python3|' tools/bin/sby
else
	sed -i '1s|^#!/usr/bin/env python3$$|#!$(ROOT)/sby-venv/bin/python3|' tools/bin/sby
endif

# OpenROAD's lemon/cudd/boost/or-tools deps are expected under ~/.local —
# install once with:
#   cd OpenROAD && ./etc/DependencyInstaller.sh -prefix $$HOME/.local
ifeq ($(UNAME),Darwin)
# Every flag below is load-bearing on macOS; see AGENTS.md before changing.
openroad:
	$(BREW)/bin/cmake -S OpenROAD -B OpenROAD/build \
		-DCMAKE_BUILD_TYPE=RELEASE \
		-DBUILD_GUI=OFF \
		-DCMAKE_DISABLE_FIND_PACKAGE_Qt5=ON \
		-DCMAKE_C_COMPILER=$(BREW)/opt/llvm/bin/clang \
		-DCMAKE_CXX_COMPILER=$(BREW)/opt/llvm/bin/clang++ \
		"-DCMAKE_PREFIX_PATH=$(HOME)/.local;$(BREW);$(BREW)/opt/icu4c" \
		-DTCL_LIBRARY=$(BREW)/opt/tcl-tk@8/lib/libtcl8.6.dylib \
		-DTCL_HEADER=$(BREW)/opt/tcl-tk@8/include/tcl-tk/tcl.h \
		-DBISON_EXECUTABLE=$(BREW)/opt/bison/bin/bison \
		-DFLEX_EXECUTABLE=$(BREW)/opt/flex/bin/flex \
		-DFLEX_INCLUDE_DIR=$(BREW)/opt/flex/include \
		-DCMAKE_C_FLAGS=-DBOOST_STACKTRACE_GNU_SOURCE_NOT_REQUIRED \
		-DCMAKE_CXX_FLAGS=-DBOOST_STACKTRACE_GNU_SOURCE_NOT_REQUIRED \
		"-DCMAKE_EXE_LINKER_FLAGS=-L$(BREW)/lib -L$(HOME)/.local/lib -L$(BREW)/opt/icu4c/lib -L$(BREW)/opt/llvm/lib/c++ -lc++ -lc++abi" \
		"-DCMAKE_SHARED_LINKER_FLAGS=-L$(BREW)/lib -L$(HOME)/.local/lib -L$(BREW)/opt/icu4c/lib -L$(BREW)/opt/llvm/lib/c++"
	$(MAKE) -C OpenROAD/build -j$(JOBS)
else
# Boost_DIR: the or-tools binary bundle drops Boost-1.87 cmake configs into
# ~/.local/lib64/cmake which shadow the 1.89 the installer builds; pin 1.89.
# Explicit -L linker dirs: some test binaries link bare -lyaml-cpp etc.
# without the ~/.local library paths (same failure class as macOS).
openroad:
	cmake -S OpenROAD -B OpenROAD/build \
		-DCMAKE_BUILD_TYPE=RELEASE \
		-DBUILD_GUI=OFF \
		-DCMAKE_DISABLE_FIND_PACKAGE_Qt5=ON \
		"-DCMAKE_PREFIX_PATH=$(HOME)/.local" \
		"-DBoost_DIR=$(HOME)/.local/lib/cmake/Boost-1.89.0" \
		"-DCMAKE_EXE_LINKER_FLAGS=-L$(HOME)/.local/lib -L$(HOME)/.local/lib64" \
		"-DCMAKE_SHARED_LINKER_FLAGS=-L$(HOME)/.local/lib -L$(HOME)/.local/lib64"
	$(MAKE) -C OpenROAD/build -j$(JOBS)
endif

# verible — chipsalliance/verible submodule pinned at an upstream RELEASE
# tag (an upstream pin, not a fork). Both OS recipes resolve the version
# from the SAME pin (git describe on the submodule), so bumping the
# submodule pointer moves both OSes together.
#   Darwin: source build via bazel (brew bazelisk; USE_BAZEL_VERSION pins
#     the bazel verible's own macOS CI uses — the tree has no .bazelversion,
#     so an unpinned bazelisk would grab latest bazel, untested upstream).
#     Installed with verible's own .github/bin/simple-install.sh (the
#     repo's macOS install path; there is no runnable :install target).
#   Linux: NO bazel required — sites like exptw have no bazel, no root and
#     an NFS home, so building is out; instead download the official
#     prebuilt linux-static tarball for the SAME tag + arch from GitHub
#     releases (network at build time is already assumed by openxc7-boost).
# Binaries land in tools/bin; bin/ holds the committed relative symlinks.
VERIBLE_BAZEL ?= 7.6.1
ifeq ($(UNAME),Darwin)
verible:
	cd verible && USE_BAZEL_VERSION=$(VERIBLE_BAZEL) PATH="$(BREW)/bin:$$PATH" \
		bazel build -c opt --noshow_progress \
		--cxxopt=-Wno-range-loop-analysis :install-binaries
	cd verible && ./.github/bin/simple-install.sh $(ROOT)/tools/bin
else
verible:
	set -e; tag=$$(git -C verible describe --tags --match='v*'); \
	arch=$$(uname -m); tb=verible-$$tag-linux-static-$$arch.tar.gz; \
	mkdir -p tools/bin tools/src; \
	test -f tools/src/$$tb || curl -fsSL -o tools/src/$$tb \
		https://github.com/chipsalliance/verible/releases/download/$$tag/$$tb; \
	tar -C tools/src -xzf tools/src/$$tb; \
	install tools/src/verible-$$tag/bin/* tools/bin/
endif

# ===========================================================================
# Physical sign-off tools (OPTIONAL; not built by `all`): KLayout DRC, Magic
# DRC and extraction, Netgen LVS.
#
#   make signoff                 # klayout magic netgen
#
# Versions are the ones LibreLane's Nix environment builds (fossi-foundation/
# nix-eda at the revision LibreLane pins), so `rb signoff` and LibreLane-based
# prechecks run the same tools.
#
# Magic and Netgen are batch builds: Tcl interpreter, no Tk, X11, OpenGL or
# Cairo. They run as `magic -dnull -noconsole` and `netgen -batch` (or
# `netgen -noconsole`); without those flags their launchers start Tk's
# console and fail. KLayout is the layout viewer. Tcl comes from brew
# tcl-tk@8 on macOS; on Linux from ~/.local when install-prereqs-linux.sh
# built it there, else from the system's tcl-devel.
signoff: klayout magic netgen

, := ,
ifeq ($(UNAME),Darwin)
SIGNOFF_TCL := --with-tcl=$(BREW)/opt/tcl-tk@8/lib --with-tcllibs=$(BREW)/opt/tcl-tk@8/lib \
	--with-tclincls=$(BREW)/opt/tcl-tk@8/include/tcl-tk
SIGNOFF_ENV := PATH="$(BREW)/opt/gnu-sed/libexec/gnubin:$(BREW)/bin:$$PATH" \
	CFLAGS="-O2 -Wno-error=implicit-function-declaration"
SIGNOFF_RPATH :=
else
SIGNOFF_TCLDIR := $(if $(wildcard $(HOME)/.local/lib/tclConfig.sh),$(HOME)/.local/lib)
SIGNOFF_TCL := $(if $(SIGNOFF_TCLDIR),--with-tcl=$(SIGNOFF_TCLDIR) --with-tcllibs=$(SIGNOFF_TCLDIR) \
	--with-tclincls=$(HOME)/.local/include)
SIGNOFF_ENV :=
SIGNOFF_RPATH := $(if $(SIGNOFF_TCLDIR),-Wl$(,)-rpath$(,)$(SIGNOFF_TCLDIR))
endif

# tools/bin/magic (the launcher script) pins CAD_ROOT to this install, as
# nix-eda's build does, so a CAD_ROOT in the caller's environment cannot
# point it at another Magic's startup scripts.
magic:
	cd magic && $(SIGNOFF_ENV) ./configure --prefix=$(ROOT)/tools $(SIGNOFF_TCL) \
		--without-tk --without-x --with-opengl=no --with-cairo=no \
		$(if $(SIGNOFF_RPATH),LDFLAGS=$(SIGNOFF_RPATH))
	$(SIGNOFF_ENV) $(MAKE) -C magic -j$(JOBS)
	$(SIGNOFF_ENV) $(MAKE) -C magic install
	{ head -n 1 tools/bin/magic; echo "export CAD_ROOT='$(ROOT)/tools/lib'"; \
		tail -n +2 tools/bin/magic; } > tools/bin/magic.tmp
	mv tools/bin/magic.tmp tools/bin/magic && chmod 755 tools/bin/magic
	tools/bin/magic --version

# Netgen's configure ignores LDFLAGS, so the RPATH goes on the make command
# line. Its defs.mak sets LD_RUN_PATH to a -Wl,-rpath flag; with LD_RUN_PATH
# also in the environment (site-env.sh) make exports that flag to the
# linker, which reads it as a directory and fails, hence `env -u`.
netgen:
	cd netgen && $(SIGNOFF_ENV) ./configure --prefix=$(ROOT)/tools $(SIGNOFF_TCL) \
		--with-tk=no --without-x
	env -u LD_RUN_PATH $(SIGNOFF_ENV) $(MAKE) -C netgen -j$(JOBS) \
		$(if $(SIGNOFF_RPATH),LDFLAGS=$(SIGNOFF_RPATH))
	env -u LD_RUN_PATH $(SIGNOFF_ENV) $(MAKE) -C netgen install \
		$(if $(SIGNOFF_RPATH),LDFLAGS=$(SIGNOFF_RPATH))
	tools/bin/netgen --version

# KLayout is not built here: it needs Qt, Ruby and Python development files.
# `make klayout` unpacks klayout.org's own build for this host into tools/;
# bin/klayout runs it.
#   Darwin: the standard (ST) app bundle for this macOS release (Qt inside
#     the bundle, the system's Ruby and Python), copied to tools/klayout.app.
#     For a release not listed below, set KLAYOUT_DMG to the dmg's path under
#     downloads/MacOS/ (https://www.klayout.de/build.html).
#   Linux: the RPM (RHEL 8 and 9 families) or deb (Ubuntu) for this distro,
#     unpacked without root into tools/klayout. Its runtime libraries (Qt 5,
#     Ruby, Python, libgit2) come from the host's packages; the recipe lists
#     any that are missing and fails. For another distro, set KLAYOUT_PKG to
#     the package's path under downloads/.
KLAYOUT_VERSION := 0.30.13
ifeq ($(UNAME),Darwin)
KLAYOUT_MACOS := $(shell sw_vers -productVersion | cut -d. -f1)
KLAYOUT_DMG ?= $(strip \
	$(if $(filter 14,$(KLAYOUT_MACOS)),ST-klayout-$(KLAYOUT_VERSION)-macOS-Sonoma-C32-1-qt5MP-RsysPsys.dmg) \
	$(if $(filter 15,$(KLAYOUT_MACOS)),ST-klayout-$(KLAYOUT_VERSION)-macOS-Sequoia-C32-1-qt5MP-RsysPsys.dmg) \
	$(if $(filter 26,$(KLAYOUT_MACOS)),ARM64/arm64ST-klayout-$(KLAYOUT_VERSION)-macOS-Tahoe-C32-1-qt5MP-RsysPsys.dmg) \
	$(if $(filter 27,$(KLAYOUT_MACOS)),ARM64/arm64ST-klayout-$(KLAYOUT_VERSION)-macOS-GoldenGate-C32-1-qt5MP-RsysPsys.dmg))
klayout:
	@test -n "$(KLAYOUT_DMG)" || { echo "no KLayout $(KLAYOUT_VERSION) bundle listed for macOS $(KLAYOUT_MACOS); set KLAYOUT_DMG" >&2; exit 1; }
	mkdir -p tools/src
	test -f tools/src/$(notdir $(KLAYOUT_DMG)) || curl -fsSL -o tools/src/$(notdir $(KLAYOUT_DMG)) \
		https://www.klayout.org/downloads/MacOS/$(KLAYOUT_DMG)
	set -e; mnt=$$(mktemp -d); \
	hdiutil attach -quiet -nobrowse -readonly -mountpoint $$mnt tools/src/$(notdir $(KLAYOUT_DMG)); \
	rm -rf tools/klayout.app; cp -R $$mnt/klayout.app tools/ || { hdiutil detach -quiet $$mnt; exit 1; }; \
	hdiutil detach -quiet $$mnt
	bin/klayout -b -v
else
KLAYOUT_PKG ?= $(shell . /etc/os-release 2>/dev/null; \
	case "$$ID:$${VERSION_ID%%.*}" in \
	(rocky:8|rhel:8|almalinux:8|centos:8) echo CentOS_8/klayout-$(KLAYOUT_VERSION)-0.x86_64.rpm ;; \
	(rocky:9|rhel:9|almalinux:9) echo RockyLinux_9/klayout-$(KLAYOUT_VERSION)-0.x86_64.rpm ;; \
	(ubuntu:*) echo Ubuntu-$${VERSION_ID%%.*}/klayout_$(KLAYOUT_VERSION)-1_amd64.deb ;; \
	esac)
KLAYOUT_LIBS := $(ROOT)/tools/klayout/usr/lib64/klayout:$(ROOT)/tools/klayout/usr/lib/klayout
klayout:
	@test -n "$(KLAYOUT_PKG)" || { echo "no klayout.org package listed for this distro; set KLAYOUT_PKG" >&2; exit 1; }
	mkdir -p tools/src
	test -f tools/src/$(notdir $(KLAYOUT_PKG)) || curl -fsSL -o tools/src/$(notdir $(KLAYOUT_PKG)) \
		https://www.klayout.org/downloads/$(KLAYOUT_PKG)
	rm -rf tools/klayout && mkdir -p tools/klayout
ifneq ($(filter %.deb,$(KLAYOUT_PKG)),)
	dpkg-deb -x tools/src/$(notdir $(KLAYOUT_PKG)) tools/klayout
else
	rpm2cpio tools/src/$(notdir $(KLAYOUT_PKG)) | (cd tools/klayout && cpio -id --quiet)
endif
	@missing=$$(LD_LIBRARY_PATH="$(KLAYOUT_LIBS)$${LD_LIBRARY_PATH:+:$$LD_LIBRARY_PATH}" \
		ldd tools/klayout/usr/bin/klayout | awk '/not found/ {print $$1}' | sort -u); \
	test -z "$$missing" || { echo "klayout: install the host packages that provide:" $$missing >&2; exit 1; }
	bin/klayout -b -v
endif

# ===========================================================================
# openXC7 — open FPGA toolchain (OPTIONAL; not built by `all`).
#
#   make openxc7                 # nextpnr-xilinx + prjxray + chipdb
#   make openxc7 CHIP_PART=xc7a100tcsg324-1   # a different 7-series part
#
# Components (submodules pinned at the openXC7 toolchain-installer's
# validated refs): nextpnr-xilinx, prjxray, prjxray-db. The in-repo `yosys`
# already provides `synth_xilinx`, so no second yosys is built. Outputs:
#   bin/{nextpnr-xilinx,bbasm,xc7frames2bit,fasm2frames}
#   tools/share/nextpnr/chipdb/<part>.bin        nextpnr chipdb (per part)
# env-macos.zsh / env-linux.sh export CHIPDB + PRJXRAY_DB_DIR so
# `rb fpga tool: openxc7` finds the chipdb and (for --bitstream) the db.
#
# nextpnr is built with BUILD_PYTHON=OFF: the chipdb generator (bbaexport)
# is standalone python and CLI place-and-route needs no bindings, so this
# sidesteps boost-python linkage entirely. The CMakeLists reads
# EIGEN3_INCLUDE_DIRS (plural) which modern Eigen3Config.cmake does not set,
# so the brew eigen3 include dir is passed explicitly (macOS). prjxray's
# vendored gflags/abseil predate cmake 4 -> CMAKE_POLICY_VERSION_MINIMUM.
# fasm2frames is a python util; bin/fasm2frames wraps it on a dedicated
# openxc7-venv carrying prjxray's requirements.
CHIP_PART ?= xc7a35tcsg324-1

# Eigen include dir, passed explicitly because nextpnr's CMakeLists reads the
# plural EIGEN3_INCLUDE_DIRS that modern Eigen3Config.cmake leaves unset.
# macOS: brew. Linux: this repo's ~/.local dep tree (OpenROAD's
# DependencyInstaller puts boost+eigen there); override for a system eigen,
# e.g. `make openxc7 EIGEN3_INC=/usr/include/eigen3`.
ifeq ($(UNAME),Darwin)
EIGEN3_INC ?= $(BREW)/include/eigen3
else
EIGEN3_INC ?= $(HOME)/.local/include/eigen3
# Private complete Boost for nextpnr (Linux). The ~/.local Boost from
# OpenROAD's DependencyInstaller is unusable for nextpnr: its headers (1.87)
# and libs (1.89) disagree so FindBoost rejects the whole package, and
# filesystem/program_options were never built. Build a self-contained static
# Boost here (openxc7-boost) with exactly the four libs nextpnr links.
BOOST_PREFIX ?= $(HOME)/.local/opt/boost-nextpnr
BOOST_VERSION ?= 1.87.0
BOOST_USCORE  := $(subst .,_,$(BOOST_VERSION))
endif

openxc7: openxc7-nextpnr openxc7-prjxray openxc7-chipdb
	@echo "openXC7 built. Source env-$(if $(filter Darwin,$(UNAME)),macos.zsh,linux.sh) for CHIPDB + PRJXRAY_DB_DIR."

openxc7-chipdb: openxc7-nextpnr
	mkdir -p tools/share/nextpnr/chipdb
	PYTHONPATH=$(ROOT)/nextpnr-xilinx/xilinx/python python3 \
		nextpnr-xilinx/xilinx/python/bbaexport.py \
		--device $(CHIP_PART) --bba tools/share/nextpnr/chipdb/$(CHIP_PART).bba
	nextpnr-xilinx/build/bbasm --le --files \
		tools/share/nextpnr/chipdb/$(CHIP_PART).bba \
		tools/share/nextpnr/chipdb/$(CHIP_PART).bin
	rm -f tools/share/nextpnr/chipdb/$(CHIP_PART).bba

ifeq ($(UNAME),Darwin)
openxc7-nextpnr:
	cd nextpnr-xilinx && git submodule update --init --recursive
	$(BREW)/bin/cmake -S nextpnr-xilinx -B nextpnr-xilinx/build \
		-DARCH=xilinx -DBUILD_GUI=OFF -DBUILD_PYTHON=OFF -DBUILD_TESTS=OFF \
		-DUSE_OPENMP=OFF -DCMAKE_BUILD_TYPE=Release \
		-DCMAKE_INSTALL_PREFIX=$(ROOT)/tools \
		-DEIGEN3_INCLUDE_DIRS=$(EIGEN3_INC)
	$(BREW)/bin/cmake --build nextpnr-xilinx/build -j$(JOBS)
	ln -sf ../nextpnr-xilinx/build/nextpnr-xilinx bin/nextpnr-xilinx
	ln -sf ../nextpnr-xilinx/build/bbasm bin/bbasm

openxc7-prjxray:
	cd prjxray && git submodule update --init --recursive
	$(BREW)/bin/cmake -S prjxray -B prjxray/build \
		-DCMAKE_BUILD_TYPE=Release -DPRJXRAY_BUILD_TESTING=OFF \
		-DCMAKE_POLICY_VERSION_MINIMUM=3.5
	$(BREW)/bin/cmake --build prjxray/build -j$(JOBS)
	test -d openxc7-venv || uv venv --python 3.11 --seed openxc7-venv
	# pip from inside prjxray/: requirements.txt has `-e third_party/fasm`
	# and `-e .` whose RELATIVE paths only resolve with CWD=prjxray.
	cd prjxray && $(ROOT)/openxc7-venv/bin/pip install --quiet -r requirements.txt
	ln -sf ../prjxray/build/tools/xc7frames2bit bin/xc7frames2bit
	printf '#!/bin/sh\nexec "%s/openxc7-venv/bin/python" "%s/prjxray/utils/fasm2frames.py" "$$@"\n' \
		"$(ROOT)" "$(ROOT)" > bin/fasm2frames
	chmod +x bin/fasm2frames
else
# Linux (validated end-to-end on AlmaLinux/Rocky 8.10, gcc 12.3.0: synth ->
# nextpnr PnR -> fasm2frames -> xc7frames2bit on the arty-a35 blinky).
# Uses this repo's ~/.local dep tree (eigen3, newer cmake/gmake on
# ~/.local/bin; system cmake on Rocky 8 is too old for prjxray's vendored
# gflags/abseil even with the policy floor) plus a PRIVATE Boost — see
# openxc7-boost below for why ~/.local Boost can't be used here.
#
# Two Linux-only fixups vs the macOS recipe:
#  * Boost: built static into BOOST_PREFIX and pinned with BOOST_ROOT +
#    Boost_NO_BOOST_CMAKE/NO_SYSTEM_PATHS so cmake ignores the shadowing
#    ~/.local 1.87 BoostConfig; Boost_USE_STATIC_LIBS keeps the binary free
#    of a runtime libboost_*.so search path. gcc-runtime libstdc++ resolves
#    via the baked LD_RUN_PATH from site-env.sh (issue #6), as for every
#    other tool here.
#  * Eigen: the ~/.local Eigen3Config sets EIGEN3_DEFINITIONS to
#    "EIGEN_MPL2_ONLY" with NO -D, so nextpnr's add_definitions() feeds the
#    compiler a bare token (a phantom "linker input file"). Rewrite that one
#    line to the well-formed flag; submodules are `ignore = dirty`, so the
#    edit is expected and idempotent (it no-ops once applied).
openxc7-nextpnr: openxc7-boost
	cd nextpnr-xilinx && git submodule update --init --recursive
	sed -i 's|add_definitions($${EIGEN3_DEFINITIONS})|add_definitions(-DEIGEN_MPL2_ONLY)|' \
		nextpnr-xilinx/CMakeLists.txt
	PATH="$(HOME)/.local/bin:$$PATH" cmake -S nextpnr-xilinx -B nextpnr-xilinx/build \
		-DARCH=xilinx -DBUILD_GUI=OFF -DBUILD_PYTHON=OFF -DBUILD_TESTS=OFF \
		-DUSE_OPENMP=ON -DCMAKE_BUILD_TYPE=Release \
		-DCMAKE_INSTALL_PREFIX=$(ROOT)/tools \
		-DCMAKE_PREFIX_PATH=$(HOME)/.local \
		-DEIGEN3_INCLUDE_DIRS=$(EIGEN3_INC) \
		-DBOOST_ROOT=$(BOOST_PREFIX) -DBoost_NO_BOOST_CMAKE=ON \
		-DBoost_NO_SYSTEM_PATHS=ON -DBoost_USE_STATIC_LIBS=ON
	PATH="$(HOME)/.local/bin:$$PATH" cmake --build nextpnr-xilinx/build -j$(JOBS)
	ln -sf ../nextpnr-xilinx/build/nextpnr-xilinx bin/nextpnr-xilinx
	ln -sf ../nextpnr-xilinx/build/bbasm bin/bbasm

# Private, self-contained static Boost for nextpnr (the four libs it links).
# Built once into BOOST_PREFIX and skipped if already present. Needed because
# the ~/.local Boost (OpenROAD's DependencyInstaller) is both incomplete
# (no filesystem/program_options) and internally inconsistent (1.87 headers,
# 1.89 libs), which makes FindBoost reject it outright.
openxc7-boost:
	test -f $(BOOST_PREFIX)/lib/libboost_filesystem.a || ( set -e; \
		mkdir -p $(HOME)/.local/src && cd $(HOME)/.local/src; \
		test -f boost_$(BOOST_USCORE).tar.bz2 || curl -fsSLO \
			https://archives.boost.io/release/$(BOOST_VERSION)/source/boost_$(BOOST_USCORE).tar.bz2; \
		rm -rf boost_$(BOOST_USCORE) && tar xf boost_$(BOOST_USCORE).tar.bz2; \
		cd boost_$(BOOST_USCORE); \
		./bootstrap.sh --prefix=$(BOOST_PREFIX) \
			--with-libraries=filesystem,thread,program_options,iostreams; \
		./b2 -j$(JOBS) --prefix=$(BOOST_PREFIX) link=static \
			threading=multi variant=release install )

openxc7-prjxray:
	cd prjxray && git submodule update --init --recursive
	# prjxray's OpenSafeFile flock()s every db file it reads. The prjxray-db
	# lives on the /auto/share NFS4 mount, where flock is unsupported and
	# raises EBADF -> fasm2frames dies (exit 1) before emitting any frames.
	# The db is read-only here, so drop the (LOCK_EX/LOCK_UN) flock calls;
	# idempotent (no-ops once applied). submodules are `ignore = dirty`.
	sed -i 's|fcntl.flock(self.fd.fileno(), fcntl.LOCK_EX)|pass  # rb_tools(nfs): flock unsupported on /auto/share NFS4|; s|fcntl.flock(self.fd.fileno(), fcntl.LOCK_UN)|pass  # rb_tools(nfs): flock unsupported on /auto/share NFS4|' \
		prjxray/prjxray/util.py
	PATH="$(HOME)/.local/bin:$$PATH" cmake -S prjxray -B prjxray/build \
		-DCMAKE_BUILD_TYPE=Release -DPRJXRAY_BUILD_TESTING=OFF \
		-DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
		-DCMAKE_PREFIX_PATH=$(HOME)/.local
	PATH="$(HOME)/.local/bin:$$PATH" cmake --build prjxray/build -j$(JOBS)
	test -d openxc7-venv || uv venv --python 3.11 --seed openxc7-venv
	# pip from inside prjxray/: requirements.txt has `-e third_party/fasm`
	# and `-e .` whose RELATIVE paths only resolve with CWD=prjxray.
	cd prjxray && $(ROOT)/openxc7-venv/bin/pip install --quiet -r requirements.txt
	ln -sf ../prjxray/build/tools/xc7frames2bit bin/xc7frames2bit
	printf '#!/bin/sh\nexec "%s/openxc7-venv/bin/python" "%s/prjxray/utils/fasm2frames.py" "$$@"\n' \
		"$(ROOT)" "$(ROOT)" > bin/fasm2frames
	chmod +x bin/fasm2frames
endif
