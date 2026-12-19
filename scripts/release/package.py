"""Build an ABI-independent CLI wheel from the tested Linux executable."""

from pathlib import Path
import platform
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile

from elftools.elf.elffile import ELFFile


def check_elf(binary, arch):
    with binary.open("rb") as stream:
        elf = ELFFile(stream)
        machine = {"x86_64": "EM_X86_64", "aarch64": "EM_AARCH64"}[arch]
        if elf["e_machine"] != machine or elf["e_type"] != "ET_EXEC":
            raise SystemExit(f"Expected a non-PIE {arch} executable")
        dynamic = elf.get_section_by_name(".dynamic")
        if dynamic is None or not any(p["p_type"] == "PT_INTERP" for p in elf.iter_segments()):
            raise SystemExit("Expected a dynamically linked executable")
        tags = list(dynamic.iter_tags())
        needed = {t.needed for t in tags if t.entry.d_tag == "DT_NEEDED"}
        required = {"libc.so.6", "libstdc++.so.6", "libgcc_s.so.1"}
        allowed = required | {"libm.so.6", "libpthread.so.0", "libdl.so.2", "ld-linux-aarch64.so.1"}
        if not required <= needed <= allowed:
            raise SystemExit(f"Unexpected runtime libraries: {needed}")
        if any(t.entry.d_tag in ("DT_RPATH", "DT_RUNPATH") for t in tags):
            raise SystemExit("Unexpected runtime search path")
        if arch == "x86_64" and not any(t.entry.d_tag == "DT_PREINIT_ARRAY" for t in tags):
            raise SystemExit("Missing x86-64-v3 startup check")


def stage(work, destination, arch, version):
    # The wheel data scheme installs the ELF directly into the scripts directory.
    stem = f"xs_gsim-{version}"
    scripts = destination / f"{stem}.data/scripts"
    scripts.mkdir(parents=True)
    shutil.copy2(work / "gsim/gsim", scripts / "gsim")
    info = destination / f"{stem}.dist-info"
    shutil.copytree(work / "deps/licenses", info / "licenses")
    (info / "WHEEL").write_text(
        "Wheel-Version: 1.0\nGenerator: gsim\nRoot-Is-Purelib: false\n"
        f"Tag: py3-none-linux_{arch}\n"
    )
    (info / "METADATA").write_text(f"""Metadata-Version: 2.4
Name: xs-gsim
Version: {version}
Summary: GSIM FIRRTL-to-C++ compiler for Linux (x86-64 and AArch64)
Project-URL: Source, https://github.com/OpenXiangShan/gsim
Description-Content-Type: text/markdown
License-File: COPYING.LESSERv3
License-File: COPYINGv3
License-File: jemalloc-COPYING

Install with `pip install xs-gsim` and run `gsim --help`.
Requires glibc 2.35 or newer and the system C++ runtime. On x86, **x86-64-v3**
is required. pip checks the platform tag but cannot check the CPU. Older CPUs
must build GSIM from source. The executable includes GMP and jemalloc.
""")


def package(work, version):
    if not re.fullmatch(r"\d+\.\d+\.\d+(?:\.dev\d+\+g[0-9a-f]+)?", version):
        raise SystemExit(f"Invalid release version: {version}")
    arch = platform.machine()
    binary = work / "gsim/gsim"
    check_elf(binary, arch)
    target = f"manylinux_2_35_{arch}"
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        stage(work, root / "stage", arch, version)
        subprocess.run([sys.executable, "-m", "wheel", "pack", "-d", root, root / "stage"], check=True)
        raw, = root.glob("*.whl")
        subprocess.run([
            sys.executable, "-m", "auditwheel", "repair", "--only-plat", "--plat", target,
            "--patcher", "none", "-w", root / "audited", raw,
        ], check=True)
        wheel = root / "audited" / f"xs_gsim-{version}-py3-none-{target}.whl"
        with zipfile.ZipFile(wheel) as archive:
            if archive.read(f"xs_gsim-{version}.data/scripts/gsim") != binary.read_bytes():
                raise SystemExit("Wheel payload differs from the native executable")
        subprocess.run([sys.executable, "-m", "twine", "check", "--strict", wheel], check=True)
        out = work / "dist"
        out.mkdir(exist_ok=True)
        shutil.copy2(wheel, out / wheel.name)


if __name__ == "__main__":
    package(Path("build/release"), sys.argv[1])
