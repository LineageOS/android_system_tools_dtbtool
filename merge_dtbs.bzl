# SPDX-License-Identifier: GPL-2.0

_MERGE_DTBS = "//system/tools/dtbtool:merge_dtbs.py"
_MKDTBOIMG = "//prebuilts/kernel-build-tools:linux-x86/bin/mkdtboimg"

# Looked up in PATH by merge_dtbs.py
_PATH_TOOLS = [
    "//external/dtc:fdtget",
    "//external/dtc:fdtoverlay",
    "//external/dtc:fdtoverlaymerge",
    "//external/dtc:fdtput",
    "//prebuilts/kernel-build-tools:linux-x86/bin/ufdt_apply_overlay",
]

_MERGE_CMD = """
            set -e
            WORK=$$(mktemp -d)
            trap 'rm -rf "$$WORK"' EXIT

            TOOLBIN=$$WORK/bin
            mkdir -p $$TOOLBIN
            for t in {path_tools}; do
                ln -s $$PWD/$$t $$TOOLBIN/
            done

            KOUT=$$WORK/kernel_out
            mkdir -p $$KOUT
            cp -a $(execpath {kernel_config})/. $$KOUT/
            chmod -R u+w $$KOUT
            (
                # The Kleaf env script is not written for `set -u`.
                set +u
                . $(execpath {kernel_env})
                export OUT_DIR=$$KOUT
                make -C $${{KERNEL_DIR}} $${{TOOL_ARGS}} O=$${{OUT_DIR}} dtbs
            )

            # Base comes from kernel_build outs (product filtered), not
            # dts/vendor/*/*.dtb* like kernel.mk: other SoC bases built by
            # kbuild fail to merge with their techpacks.
            DTS=$$(echo $$KOUT/arch/*/boot/dts/vendor)
            BASE=$$WORK/base
            MERGED=$$WORK/out
            mkdir -p $$BASE $$MERGED
            find $$DTS -mindepth 2 -maxdepth 2 -type f \\( -name '*.dtb' -o -name '*.dtbo' \\) -delete
            for f in $(locations {kernel_build}); do
                case "$$f" in
                    *.dtb|*.dtbo) cp "$$f" $$BASE/ ;;
                esac
            done

            PATH=$$TOOLBIN:$$PATH python3 $(execpath {merge_dtbs}) \\
                --base $$BASE --techpack $$DTS --out $$MERGED

            DTBS=$$(find $$MERGED -type f -name '*.dtb' | sort)
            DTBOS=$$(find $$MERGED -type f -name '*.dtbo' | sort)
            if [ -z "$$DTBS" ] || [ -z "$$DTBOS" ]; then
                echo "ERROR: no merged dtb or dtbo for {kernel_build}" >&2
                exit 1
            fi
            cat $$DTBS > $(execpath {tv}/dtb.img)
            $(execpath {mkdtboimg}) create $(execpath {tv}/dtbo.img) --page_size={page_size} $$DTBOS
"""

def target_merged_dtb(tv, kernel_build, page_size = 4096):
    """Builds merged dtb.img and dtbo.img like kernel.mk with BOARD_USES_QCOM_MERGE_DTBS_SCRIPT.

    kernel_build only exports the device trees in its outs, not the techpack
    overlays, so `make dtbs` is rerun against its public _env and _config
    targets. The action is local because the env needs the source tree.

    Args:
      tv: <msm_target>_<variant>, used for naming.
      kernel_build: label of the kernel_build.
      page_size: page size passed to mkdtboimg.
    """
    kernel_env = "{}_env".format(kernel_build)
    kernel_config = "{}_config".format(kernel_build)

    native.genrule(
        name = "{}_merged_dtb".format(tv),
        srcs = [
            # Also ensures the hermetic toolchain used by the env script exists.
            kernel_build,
            kernel_env,
            kernel_config,
        ],
        outs = [
            "{}/dtb.img".format(tv),
            "{}/dtbo.img".format(tv),
        ],
        tools = [_MERGE_DTBS, _MKDTBOIMG] + _PATH_TOOLS,
        local = True,
        cmd = _MERGE_CMD.format(
            tv = tv,
            kernel_build = kernel_build,
            kernel_env = kernel_env,
            kernel_config = kernel_config,
            merge_dtbs = _MERGE_DTBS,
            mkdtboimg = _MKDTBOIMG,
            path_tools = " ".join(["$(execpath {})".format(t) for t in _PATH_TOOLS]),
            page_size = page_size,
        ),
    )
