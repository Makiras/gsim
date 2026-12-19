# GSIM: A Fast RTL Simulator for Large-Scale Designs

GSIM accepts chirrtl, and compiles it to C++

## Install the Linux CLI (x86-64 and AArch64)

```sh
python3 -m pip install xs-gsim
gsim --version
gsim --dir out design.fir
```

Both wheels target `manylinux_2_35`: glibc 2.35+ and the system C++ runtime.
The **x86-64 build requires x86-64-v3** CPU and OS support. pip only checks
the `x86_64` platform tag, so it can install the wheel on older CPUs. GSIM
checks before startup and prints a diagnostic. Build from source on those hosts.
The AArch64 build targets Armv8-A.

The wheels install the same Clang 21 executable as the corresponding
[GitHub Release](https://github.com/OpenXiangShan/gsim/releases). GMP and
jemalloc are linked statically; the C and C++ runtimes are linked dynamically.
No Python bindings or compiler are needed to run the installed command.

## Releases

Ordinary pushes to `master` produce GitHub prereleases named
`master-YYYY-MM-DD-<sha>`. To release a stable version, apply one of
`release:patch`, `release:minor` or `release:major` before merging a PR.
The first release is `v0.1.0`. Later releases bump the selected component of
the latest stable version on master. Only stable wheels go to PyPI; pin them
with e.g. `xs-gsim==0.1.0`. GitHub also provides Clang 19 builds and SHA256SUMS.

Before the first release, create the three labels and configure PyPI Trusted
Publishing for `xs-gsim`, workflow `build-release.yml`, environment `pypi`.

## Prerequisites

+ Install [GMP](https://gmplib.org/), [clang 19(+)](https://clang.llvm.org/).

## Quike Start

+ GSIM provides 4 RISC-V cores ready for simulation: [ysyx3](https://ysyx.oscc.cc/), [Rocket](https://github.com/chipsalliance/rocket-chip), [BOOM](https://github.com/riscv-boom/riscv-boom), [XiangShan](https://github.com/OpenXiangShan/XiangShan).

+ To try GSIM, using
    ```
    $ make init
    $ make run dutName=core
    ```
+ Set core to `ysyx3`, `rocket`, `small-boom`, `large-boom`, `minimal-xiangshan` or `default-xiangshan`

## Usage

+ Run `make build-gsim` to build GSIM
+ Build a static binary locally with `make STATIC=1 build-gsim`.
+ Run `build/gsim/gsim $(chirrtl-file)` to compile chirrtl to C++
+ Refer to `build/gsim/gsim --help` for more information
+ See [C++ harness example](https://github.com/jaypiper/simulator/blob/master/emu/emu.cpp) to know how it interacts with the emitted C++ code.

## Debug logs & dumps

+ By default `gsim` runs quietly (`LogLevel=0`, dump disabled). Enable lightweight stage logs with `--log-level=1` (prints pass begin/end). Use `--log-level=2` for verbose constant-analysis traces; expect a lot more stderr.
+ Graph dumps: `--dump` turns on both DOT and JSON dumps for every stage; `--dump-json` / `--dump-dot` turn on a single format. Combine with `--dump-stages=a,b,c` to limit which stages emit (e.g., `AfterSplitNodes,ConstantAnalysis`). Set `--dir=tmp-out/gsim-dumps` to choose the output directory.
+ Extra debugging artifacts: `--dump-assign-tree` includes assignTree structure in JSON dumps; `--dump-const-status` writes `<name>_<stage>_ConstStatus.json` with per-node constant-analysis status.
+ Example: `build/gsim/gsim --dir tmp-out/gsim-dumps --dump --dump-stages=AfterSplitNodes,ConstantAnalysis --dump-assign-tree --log-level=1 ready-to-run/TestHarness-rocket.fir`


## Papers and Presentations
### GSIM: Accelerating RTL Simulation for Large-Scale Design
Lu Chen, Dingyi Zhao, Zihao Yu, Ninghui Sun, Yungang Bao

Design Automation Conference (DAC), 2025

[Paper PDF](https://github.com/jaypiper/simulator/blob/master/docs/dac-gsim.pdf) | [Slides](https://github.com/jaypiper/simulator/blob/master/docs/2025-6-26-dac.pdf) | [Chinese Slides](https://github.com/jaypiper/simulator/blob/master/docs/2025-4-9.pdf)
