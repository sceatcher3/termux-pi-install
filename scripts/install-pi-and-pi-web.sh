#!/data/data/com.termux/files/usr/bin/bash
# ============================================================================
# ZeroTermux / Termux 一键安装 Pi + Pi Web
#
# 用法：
#   bash install-pi-and-pi-web.sh
#   （可选）改用其他镜像源：
#   NPM_REGISTRY=https://registry.npmjs.org bash install-pi-and-pi-web.sh
#
# 说明：
#   - 只适用于 Termux / ZeroTermux（Android）。
#   - 安装内容：pi（@earendil-works/pi-coding-agent）与 pi-web（@agegr/pi-web）。
#   - 镜像源默认使用阿里云：
#       * Termux 软件源：https://mirrors.aliyun.com/termux/
#       * npm 源：https://registry.npmmirror.com（阿里云/淘宝 npm 镜像，原 npm.taobao.org）
#   - 重复运行本脚本是安全的（幂等）。
# ============================================================================
set -uo pipefail

NPM_REGISTRY="${NPM_REGISTRY:-https://registry.npmmirror.com}"
TERMUX_MIRROR_BASE="${TERMUX_MIRROR_BASE:-https://mirrors.aliyun.com/termux}"
PI_PKG="${PI_PKG:-@earendil-works/pi-coding-agent}"
PI_WEB_PKG="${PI_WEB_PKG:-@agegr/pi-web}"

PREFIX="${PREFIX:-/data/data/com.termux/files/usr}"
LOG_FILE="$PREFIX/tmp/pi-pty-build.log"

info() { printf '\033[1;34m[信息]\033[0m %s\n' "$*"; }
ok()   { printf '\033[1;32m[完成]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[注意]\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31m[错误]\033[0m %s\n' "$*" >&2; exit 1; }

# ---------------------------------------------------------------- 0. 环境检查
command -v pkg >/dev/null 2>&1 || die "未找到 pkg 命令。请在 ZeroTermux / Termux 中运行本脚本。"
[ -d "$PREFIX" ] || die "未找到 Termux 前缀目录：$PREFIX"

if [ "$(id -u)" = "0" ]; then
  warn "检测到 root 用户，Termux 原生环境通常不建议用 root 运行。"
fi

# ------------------------------------------------- 1. 切换阿里云软件源并更新
APT_SOURCES_DIR="$PREFIX/etc/apt"

# 把 sources.list 里的 Termux 仓库地址改写为阿里云镜像。
# 阿里云的目录布局：termux-main -> suite stable；termux-root -> suite root；termux-x11 -> suite x11。
# 返回 0 表示有改动，1 表示没有改动。
switch_termux_sources() {
  local file="$1" tmp changed=0 line deb_type url suite rest repo new_suite
  tmp="$file.tmp.$$"
  : > "$tmp"
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      \#*|'') printf '%s\n' "$line" >> "$tmp"; continue ;;
    esac
    read -r deb_type url suite rest <<<"$line"
    repo=""
    new_suite=""
    case "$url" in
      *termux-main*|*termux-packages-24*) repo="termux-main"; new_suite="stable" ;;
      *termux-root*|*termux-root-packages-24*) repo="termux-root"; new_suite="root" ;;
      *termux-x11*|*x11-packages*) repo="termux-x11"; new_suite="x11" ;;
    esac
    if [ -n "$repo" ]; then
      line="$deb_type $TERMUX_MIRROR_BASE/$repo $new_suite${rest:+ $rest}"
      changed=1
    fi
    printf '%s\n' "$line" >> "$tmp"
  done < "$file"
  if [ "$changed" = "1" ]; then
    cp "$file" "$file.bak.$(date +%Y%m%d%H%M%S)" 2>/dev/null || true
    mv "$tmp" "$file"
    return 0
  fi
  rm -f "$tmp"
  return 1
}

info "1/6 切换 Termux 软件源为阿里云镜像..."
APT_CHANGED_FILES=""
if [ -f "$APT_SOURCES_DIR/sources.list" ] || [ -d "$APT_SOURCES_DIR/sources.list.d" ]; then
  for f in "$APT_SOURCES_DIR/sources.list" "$APT_SOURCES_DIR"/sources.list.d/*.list; do
    [ -f "$f" ] || continue
    if switch_termux_sources "$f"; then
      APT_CHANGED_FILES="$APT_CHANGED_FILES $f"
      ok "已切换软件源：$f"
    fi
  done
else
  warn "未找到 $APT_SOURCES_DIR/sources.list，跳过软件源切换。"
fi

info "    更新软件索引（pkg update）..."
if ! pkg update -y; then
  if [ -n "$APT_CHANGED_FILES" ]; then
    warn "阿里云镜像更新失败，恢复原有软件源后重试..."
    for f in $APT_CHANGED_FILES; do
      latest_bak="$(ls -1t "$f".bak.* 2>/dev/null | head -n 1)"
      if [ -n "$latest_bak" ]; then cp "$latest_bak" "$f"; fi
    done
    pkg update -y || die "pkg update 失败。请检查网络后重试。"
  else
    die "pkg update 失败。请检查网络后重试。"
  fi
fi

info "    升级已安装的软件包（pkg upgrade）..."
pkg upgrade -y || warn "pkg upgrade 未完全成功，继续安装（如后续报错请重新运行本脚本）。"

# ---------------------------------------------------------------- 2. 安装依赖
info "2/6 安装依赖：Node.js、npm、Git、ripgrep、fd、Python 及编译工具..."
# build-essential = clang + make + pkg-config，用于编译 node-pty（Pi Web 的终端功能）。
pkg install -y nodejs npm git ripgrep fd python build-essential \
  || pkg install -y nodejs npm git ripgrep fd python clang make pkg-config \
  || die "依赖安装失败，请检查网络后重试。"

# ---------------------------------------------------------------- 3. 版本检查
info "3/6 检查 Node.js 版本（要求 >= 22.19.0）..."
NODE_VERSION="$(node -v 2>/dev/null || true)"
[ -n "$NODE_VERSION" ] || die "node 安装失败。"

if ! node -e 'const v=process.versions.node.split(".").map(Number); const ok=(v[0]>22)||(v[0]===22&&v[1]>=19); process.exit(ok?0:1)'; then
  die "Node.js 版本过低：$NODE_VERSION（需要 >= 22.19.0）。请先执行 pkg upgrade 或在 ZeroTermux 中切换较新的软件源。"
fi
ok "Node.js $NODE_VERSION"

# ---------------------------------------------------------------- 4. npm 配置
info "4/6 配置 npm（阿里云 npmmirror 镜像 + Termux 原生模块编译头文件）..."
npm config set registry "$NPM_REGISTRY"
npm config set fund false
npm config set audit false

# 让 node-gyp 使用 Termux 自带、已打补丁的 Node 头文件，避免下载官方头文件后编译失败。
if [ -f "$PREFIX/include/node/common.gypi" ]; then
  npm config set nodedir "$PREFIX"
else
  warn "未找到 $PREFIX/include/node/common.gypi；编译原生模块时可能要下载 Node 头文件。"
fi

# ---------------------------------------------------------------- 5. 安装 Pi 与 Pi Web
info "5/6 安装 Pi（$PI_PKG）..."
npm install -g --ignore-scripts "$PI_PKG" || die "Pi 安装失败。"

info "    安装 Pi Web（$PI_WEB_PKG），包较大请耐心等待..."
npm install -g --ignore-scripts "$PI_WEB_PKG" || die "Pi Web 安装失败。"

# ------------------------------------------------- 6. 编译 node-pty（Pi Web 终端用）
info "6/6 编译 node-pty 原生模块（Pi Web 的网页终端依赖，首次约 1~3 分钟）..."

NPM_GLOBAL_ROOT="$(npm root -g)"
NODE_PTY_DIR=""
for d in "$NPM_GLOBAL_ROOT/@agegr/pi-web/node_modules/node-pty" "$NPM_GLOBAL_ROOT/node-pty"; do
  if [ -d "$d" ]; then NODE_PTY_DIR="$d"; break; fi
done
if [ -z "$NODE_PTY_DIR" ]; then
  NODE_PTY_DIR="$(find "$NPM_GLOBAL_ROOT" -maxdepth 6 -type d -name node-pty 2>/dev/null | head -n 1)"
fi

if [ -z "$NODE_PTY_DIR" ] || [ ! -f "$NODE_PTY_DIR/binding.gyp" ]; then
  warn "未找到 node-pty 目录，跳过编译。Pi Web 的终端功能可能不可用，其余功能正常。"
else
  # Android/Bionic 没有 libutil，node-pty 默认会链接 -lutil 导致失败。
  # 上游尚未合并该修复，这里直接删掉 binding.gyp 里的 '-lutil'。
  if grep -q -- "-lutil" "$NODE_PTY_DIR/binding.gyp"; then
    sed -i "s/'-lutil'//g" "$NODE_PTY_DIR/binding.gyp"
    ok "已修补 node-pty 的 binding.gyp（去掉 -lutil）"
  fi

  # 找 npm 自带的 node-gyp，避免额外下载。
  NODE_GYP="$NPM_GLOBAL_ROOT/npm/node_modules/node-gyp/bin/node-gyp.js"
  if [ ! -f "$NODE_GYP" ]; then
    NODE_GYP="$(find "$NPM_GLOBAL_ROOT/npm" -type f -path '*node-gyp/bin/node-gyp.js' 2>/dev/null | head -n 1)"
  fi

  mkdir -p "$PREFIX/tmp"
  PTY_BUILD_OK=0
  if [ -n "$NODE_GYP" ] && [ -f "$NODE_GYP" ]; then
    if ( cd "$NODE_PTY_DIR" && CC=clang CXX=clang++ npm_config_nodedir="$PREFIX" node "$NODE_GYP" rebuild ) >"$LOG_FILE" 2>&1; then
      PTY_BUILD_OK=1
    fi
  else
    if ( cd "$NODE_PTY_DIR" && CC=clang CXX=clang++ npm_config_nodedir="$PREFIX" npx --yes node-gyp rebuild ) >"$LOG_FILE" 2>&1; then
      PTY_BUILD_OK=1
    fi
  fi

  if [ "$PTY_BUILD_OK" = "1" ] && [ -f "$NODE_PTY_DIR/build/Release/pty.node" ]; then
    ok "node-pty 编译成功"
    # 快速冒烟测试
    if node -e '
      const pty = require(process.argv[1]);
      const sh = (process.env.PREFIX || "/data/data/com.termux/files/usr") + "/bin/sh";
      const t = pty.spawn(sh, ["-c", "echo pty-ok"], { cols: 80, rows: 24 });
      let out = "";
      t.onData(d => { out += d; });
      t.onExit(() => process.exit(out.includes("pty-ok") ? 0 : 1));
      setTimeout(() => process.exit(1), 8000);
    ' "$NODE_PTY_DIR"; then
      ok "node-pty 冒烟测试通过"
    else
      warn "node-pty 能编译但冒烟测试失败，Pi Web 的终端功能可能不正常。"
    fi
  else
    warn "node-pty 编译失败：Pi Web 仍可启动，但网页终端功能可能不可用。"
    warn "编译日志：$LOG_FILE（尾部 15 行如下）"
    tail -n 15 "$LOG_FILE" 2>/dev/null || true
  fi
fi

# ---------------------------------------------------------------- 验证与结束
info "验证安装结果..."
PI_VER="$(pi --version 2>/dev/null || true)"
PI_WEB_VER="$(pi-web --version 2>/dev/null || true)"
[ -n "$PI_VER" ] && ok "pi 版本：$PI_VER" || warn "pi 命令不可用，请重新打开终端后再试：pi --version"
[ -n "$PI_WEB_VER" ] && ok "pi-web 版本：$PI_WEB_VER" || warn "pi-web 命令不可用，请重新打开终端后再试：pi-web --version"
command -v rg >/dev/null 2>&1 && ok "ripgrep 已安装" || warn "未找到 rg，Pi 的 grep 工具可能不可用：pkg install ripgrep"
command -v fd >/dev/null 2>&1 && ok "fd 已安装" || warn "未找到 fd，Pi 的 find 工具可能不可用：pkg install fd"

cat <<'EOF'

==================== 安装完成 ====================

1) 启动 Pi（命令行）：
     cd ~
     pi
   首次使用在 Pi 里输入 /login 配置模型/API Key。

2) 启动 Pi Web（网页界面）：
     pi-web --no-open
   然后在手机浏览器打开：http://127.0.0.1:30141
   - 手机本地访问用默认 127.0.0.1 即可；
   - 如果想让局域网内其他设备访问：
       PI_WEB_PASSWORD=你的密码 pi-web -H 0.0.0.0 --no-open
     再用 http://手机IP:30141 打开。
   - 首次启动时 Next.js 会自动下载 WASM 版编译器（@next/swc-wasm-nodejs），
     需要保持网络可用，之后会缓存。

3) 可选：
   - 访问手机共享存储：termux-setup-storage
   - 剪贴板支持：安装 Termux:API 应用后执行 pkg install termux-api
   - Pi 已自带 Termux 适配；可在 ~/.pi/agent/AGENTS.md 写入 Termux 使用说明。

提示：后续升级直接再次运行本脚本即可（会自动重装最新版并重新编译 node-pty）。
注意：不要用 npm update -g 直接升级 pi-web，否则 node-pty 会因未打补丁而编译失败。

==================================================
EOF
