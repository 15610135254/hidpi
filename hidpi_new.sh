#!/bin/bash

# hidpi_new.sh
#
# 目标：解决 Apple Silicon（例如 M2）+ HDMI 外接屏在睡眠唤醒后 HiDPI 配置“突然失效”的问题。
# 做法：运行前自动从 hidpi.sh 生成一个“保留 EDID、优先使用 EDID 获取 VID/PID”的派生脚本并执行。
#
# 说明：不修改原始 hidpi.sh，方便你随时回退对比。

set -euo pipefail

script_dir="$(cd "$(dirname "$0")" && pwd)"
src_script="${script_dir}/hidpi.sh"
derived_script="${script_dir}/hidpi_new.derived.sh"

if [[ ! -f "${src_script}" ]]; then
  # 不把上游 hidpi.sh 入库：缺失时自动拉取官方版本
  src_script="${script_dir}/hidpi_upstream.sh"
  if [[ ! -f "${src_script}" ]]; then
    if command -v curl >/dev/null 2>&1; then
      curl -fsSL "https://raw.githubusercontent.com/xzhih/one-key-hidpi/master/hidpi.sh" -o "${src_script}"
      chmod +x "${src_script}"
    else
      echo "缺少 hidpi.sh 且系统没有 curl，无法自动下载" >&2
      exit 1
    fi
  fi
fi

export script_dir src_script derived_script

python3 - <<'PY'
import os
import re
import sys

script_dir = os.environ["script_dir"]
src_script = os.environ["src_script"]
derived_script = os.environ["derived_script"]

with open(src_script, "r", encoding="utf-8", errors="replace") as f:
    s = f.read()

# 1) Apple Silicon：优先用 EDID 获取 VID/PID。
old_init_block = r"""    if [[ $is_applesilicon == true ]]; then
        get_vidpid_applesilicon
    else
        get_edid
    fi"""

new_init_block = r"""    # Apple Silicon 上外接显示器通常是有 EDID 的，但未必暴露 IODisplayEDID 字段（尤其 HDMI）。
    # 所以：
    # - 能读到 IODisplayEDID：用原 get_edid
    # - 否则：从 ioreg 的 Metadata 里提取 EDID（get_edid_metadata_applesilicon）
    if [[ $is_applesilicon == true ]]; then
        if ioreg -lw0 | grep -qi "IODisplayEDID"; then
            get_edid
        else
            get_edid_metadata_applesilicon
        fi
    else
        get_edid
    fi"""

if old_init_block not in s:
    sys.stderr.write("未找到预期的 init() Apple Silicon 选择代码块，无法自动派生\n")
    sys.exit(2)

s = s.replace(old_init_block, new_init_block)

# 2) 保留 EDID：enable_hidpi() 不再删除 IODisplayEDID/EDid 相关行。
# 原脚本这里会把生成 plist 里的 EDID 删掉，导致 macOS 在链路重建时更容易匹配不到 override。
pattern = (
    r"\n"
    r"\s*sed -i \"\" \"/\.\*IODisplayEDID/d\" \$\{?dpiFile\}?\n"
    r"\s*sed -i \"\" \"/\.\*EDid/d\" \$\{?dpiFile\}?\n"
)
s = re.sub(pattern, "\n", s, flags=re.MULTILINE)

# 1.1) Apple Silicon：从 ioreg 的 Metadata 中提取 EDID（用于 HDMI 等场景）。
if "function get_edid_metadata_applesilicon()" not in s:
    fn = r"""

# Apple Silicon HDMI 场景：从 ioreg -l 的 Metadata 里找 EDID + ProductName
function get_edid_metadata_applesilicon() {
    local selection=0
    local index=0

    local lines
    lines=$(python3 - <<'PY_META'
import re
import subprocess

txt = subprocess.check_output(["ioreg", "-l"], text=True, errors="replace")

rx = re.compile(r'"Metadata"\s*=\s*\{[^\n]*?"EDID"=<([0-9a-fA-F]+)>[^\n]*?"ProductName"="([^"]+)"', re.I)

seen = set()
out = []
for m in rx.finditer(txt):
    edid = m.group(1).lower()
    name = m.group(2)
    if len(edid) < 24:
        continue
    vendor_hex = edid[16:20]
    product_hex = edid[22:24] + edid[20:22]
    key = (vendor_hex, product_hex, name, edid)
    if key in seen:
        continue
    seen.add(key)
    out.append(key)

for vendor_hex, product_hex, name, edid in out:
    print(f"{vendor_hex}\t{product_hex}\t{name}\t{edid}")
PY_META
)

    if [[ -z "${lines}" ]]; then
        get_vidpid_applesilicon
        return 0
    fi

    IFS=$'\n' read -r -d '' -a arr <<<"${lines}" || true

    if [[ ${#arr[@]} -ge 2 ]]; then
        echo ""
        echo "                      ${langMonitors}                      "
        echo "--------------------------------------------------------"
        echo "   ${langIndex}   |   ${langVendorID}   |   ${langProductID}   |   ${langMonitorName}"
        echo "--------------------------------------------------------"

        for l in "${arr[@]}"; do
            let index++
            vendor_hex=$(printf "%s" "$l" | cut -f1)
            product_hex=$(printf "%s" "$l" | cut -f2)
            name=$(printf "%s" "$l" | cut -f3)
            printf "    %d    |    %s    |     %s    |  %s\n" ${index} ${vendor_hex} ${product_hex} "${name}"
        done

        echo "--------------------------------------------------------"
        read -p "${langChooseDis}: " selection
        case $selection in
        [[:digit:]]*)
            if ((selection < 1 || selection > index)); then
                echo "${langEnterError}"
                exit 1
            fi
            let selection-=1
            chosen=${arr[$selection]}
            ;;
        *)
            echo "${langEnterError}"
            exit 1
            ;;
        esac
    else
        chosen=${arr[0]}
    fi

    vendor_hex=$(printf "%s" "$chosen" | cut -f1)
    product_hex=$(printf "%s" "$chosen" | cut -f2)
    EDID=$(printf "%s" "$chosen" | cut -f4)

    VendorID=$((0x${vendor_hex}))
    ProductID=$((0x${product_hex}))
    Vid=($(printf '%x\n' ${VendorID}))
    Pid=($(printf '%x\n' ${ProductID}))
}
"""

    anchor = "\n# For Apple silicon there is no EDID. Get VID/PID in other way\n"
    if anchor in s:
        s = s.replace(anchor, fn + anchor, 1)
    else:
        s = s.replace("\nfunction get_vidpid_applesilicon() {\n", fn + "\nfunction get_vidpid_applesilicon() {\n", 1)

# 2.1) enable_hidpi() 现在会保留 IODisplayEDID，因此必须把占位符 EDid 替换为真实 base64 EDID。
# 原脚本在非 patch 路径会删除 EDID 行；我们改为保留，因此需要补上替换逻辑。
def inject_edid_base64_into_enable(text: str) -> str:
    m = re.search(r"function\s+enable_hidpi\s*\(\)\s*\{.*?\n\}", text, flags=re.S)
    if not m:
        return text
    block = m.group(0)
    if "s:EDid:${EDid}:g" in block or "EDid=$(printf ${EDID}" in block:
        return text

    insert = (
        "    # 保留 IODisplayEDID 时，把占位符替换为真实 EDID\n"
        "    if [[ -n \"${EDID:-}\" ]]; then\n"
        "        EDid=$(printf '%s' \"${EDID}\" | xxd -r -p | base64 | tr -d '\\n')\n"
        "        /usr/bin/sed -i \"\" \"s:EDid:${EDid}:g\" ${dpiFile}\n"
        "    fi\n"
    )

    if "\n    main\n" not in block:
        return text
    block2 = block.replace("\n    main\n", "\n    main\n" + insert, 1)
    return text[:m.start()] + block2 + text[m.end():]

s = inject_edid_base64_into_enable(s)

# 3) 多 PID 兜底：睡眠唤醒后 macOS 可能会用另一组 ProductID 来匹配 Overrides。
# 为同一台外接屏（同 VendorID + 同 ProductName）收集可能出现的 ProductID，并在生成 tmp 文件时复制一份。

helpers = r"""

function collect_extra_pids() {
    EXTRA_PIDS=()
    local out
    out=$(python3 - "$VendorID" "$ProductID" <<'PY_EXTRA_PIDS'
import re
import subprocess
import sys

vendor = int(sys.argv[1])
current_pid = int(sys.argv[2])

try:
    txt = subprocess.check_output(["ioreg", "-l"], text=True, errors="replace")
except Exception:
    sys.exit(0)

# 尽量只取同一台屏：同 VendorID 且 ProductName 一致。
entries = []
rx = re.compile(
    r"LegacyManufacturerID\"?=([0-9]+).*?ProductID\"?=([0-9]+).*?ProductName\"?=\"([^\"]+)\""
)

for m in rx.finditer(txt):
    v = int(m.group(1))
    p = int(m.group(2))
    name = m.group(3)
    if v == vendor:
        entries.append((p, name))

if not entries:
    sys.exit(0)

prod_name = None
for p, name in entries:
    if p == current_pid:
        prod_name = name
        break

if prod_name is None:
    prod_name = entries[0][1]

pids = sorted({p for p, name in entries if name == prod_name and p != current_pid})
print(" ".join(format(p, "x") for p in pids))
PY_EXTRA_PIDS
)

    if [[ -n "${out}" ]]; then
        read -r -a EXTRA_PIDS <<<"${out}"
    fi
}

function duplicate_overrides_for_extra_pids() {
    if [[ ${#EXTRA_PIDS[@]} -eq 0 ]]; then
        return 0
    fi

    local vendor_dir="${currentDir}/tmp/DisplayVendorID-${Vid}"
    local src_plist="${vendor_dir}/DisplayProductID-${Pid}"
    local src_icns="${vendor_dir}/DisplayProductID-${Pid}.icns"

    if [[ ! -f "${src_plist}" ]]; then
        return 0
    fi

    for ep in "${EXTRA_PIDS[@]}"; do
        if [[ -z "${ep}" || "${ep}" == "${Pid}" ]]; then
            continue
        fi

        cp -f "${src_plist}" "${vendor_dir}/DisplayProductID-${ep}" || true
        if [[ -f "${src_icns}" ]]; then
            cp -f "${src_icns}" "${vendor_dir}/DisplayProductID-${ep}.icns" || true
        fi
    done
}
"""

if "function collect_extra_pids()" not in s:
    # 插入位置：紧挨着 "# enable" 之前，保证后面 enable_* 可以直接调用。
    anchor = "\n# enable\n"
    if anchor not in s:
        sys.stderr.write("未找到插入锚点（# enable），无法注入多 PID 兜底逻辑\n")
        sys.exit(3)
    s = s.replace(anchor, helpers + anchor)

# init() 中在打印 VID:PID 后收集额外 PID
init_echo = r'    echo "$langMonitVIDPID $Vid:$Pid"'
if init_echo in s:
    s = s.replace(init_echo, init_echo + "\n\n    collect_extra_pids")

# enable_hidpi / enable_hidpi_with_patch 在 end 之前复制一份给额外 PID
def inject_before_end(func_name: str, text: str) -> str:
    # 在函数体内第一个单独的 end 调用前插入
    # 这里用保守策略：只替换该函数里第一次出现的 "\n    end\n"
    m = re.search(r"function\s+%s\s*\(\)\s*\{.*?\n\s*end\n" % re.escape(func_name), text, flags=re.S)
    if not m:
        return text
    block = m.group(0)
    if "duplicate_overrides_for_extra_pids" in block:
        return text
    block2 = block.replace("\n    end\n", "\n    duplicate_overrides_for_extra_pids\n    end\n", 1)
    return text[:m.start()] + block2 + text[m.end():]

s = inject_before_end("enable_hidpi", s)
s = inject_before_end("enable_hidpi_with_patch", s)

with open(derived_script, "w", encoding="utf-8") as f:
    f.write(s)

os.chmod(derived_script, 0o755)
PY
exec "${derived_script}" "$@"
