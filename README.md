# termux-pi-install

在 Android 的 ZeroTermux / Termux 上一键安装 [Pi](https://pi.dev)（`@earendil-works/pi-coding-agent`）与 [Pi Web](https://github.com/agegr/pi-web)（`@agegr/pi-web`）的安装脚本。

## 功能

- 自动把 Termux 软件源切换到阿里云镜像（`termux-main` / `termux-root` / `termux-x11`，自动映射 suite；`pkg update` 失败时自动回滚到原软件源）
- npm 默认使用阿里云 npmmirror 镜像（`https://registry.npmmirror.com`）
- 安装 Node.js、npm、Git、ripgrep、fd、Python 与编译工具（`build-essential`）
- 安装 pi 与 pi-web
- 自动修补并编译 `node-pty`（去掉 Android/Bionic 不存在的 `-lutil` 链接），让 Pi Web 的网页终端可用，并做一次冒烟测试
- 幂等：可重复运行，用于首次安装或升级

## 环境要求

- ZeroTermux 或 Termux（Android）
- Node.js `>= 22.19.0`（脚本会检查；Termux 仓库提供 26.x / 24.x LTS）
- 首次运行需要联网

## 使用方法

```bash
pkg install git -y
git clone https://github.com/sceatcher3/termux-pi-install.git
cd termux-pi-install
bash scripts/install-pi-and-pi-web.sh
```

也可以只把 `scripts/install-pi-and-pi-web.sh` 一个文件拷到手机，在 ZeroTermux 里执行：

```bash
bash install-pi-and-pi-web.sh
```

如果文件放在 `/sdcard`，先执行 `termux-setup-storage` 授权。

### 可选环境变量

| 变量 | 默认值 | 说明 |
| --- | --- | --- |
| `NPM_REGISTRY` | `https://registry.npmmirror.com` | npm 镜像源（阿里云 npmmirror） |
| `TERMUX_MIRROR_BASE` | `https://mirrors.aliyun.com/termux` | Termux 软件源镜像前缀 |
| `PI_PKG` | `@earendil-works/pi-coding-agent` | Pi 包名 |
| `PI_WEB_PKG` | `@agegr/pi-web` | Pi Web 包名 |

示例：

```bash
# 改用 npm 官方源
NPM_REGISTRY=https://registry.npmjs.org bash scripts/install-pi-and-pi-web.sh

# 改用清华 Termux 镜像
TERMUX_MIRROR_BASE=https://mirrors.tuna.tsinghua.edu.cn/termux bash scripts/install-pi-and-pi-web.sh
```

## 安装之后

1. 启动 Pi（命令行）：

   ```bash
   cd ~
   pi
   ```

   首次使用在 Pi 里输入 `/login` 配置模型 / API Key。

2. 启动 Pi Web（网页界面）：

   ```bash
   pi-web --no-open
   ```

   然后在手机浏览器打开 `http://127.0.0.1:30141`。

   如需局域网内其他设备访问：

   ```bash
   PI_WEB_PASSWORD=你的密码 pi-web -H 0.0.0.0 --no-open
   ```

   再用 `http://手机IP:30141` 打开。

3. 可选：
   - 访问手机共享存储：`termux-setup-storage`
   - 剪贴板支持：安装 Termux:API 应用后执行 `pkg install termux-api`
   - Pi 已自带 Termux 适配；可在 `~/.pi/agent/AGENTS.md` 写入 Termux 使用说明

## 脚本流程

1. 检查当前环境是 Termux / ZeroTermux，切换 Termux 软件源到阿里云镜像并更新
2. 安装依赖：`nodejs` `npm` `git` `ripgrep` `fd` `python` `build-essential`（失败则回退为 `clang` `make` `pkg-config`）
3. 检查 Node.js 版本 `>= 22.19.0`
4. 配置 npm：镜像源、`nodedir=$PREFIX`（让 node-gyp 使用 Termux 自带、已打补丁的 Node 头文件）
5. 安装 Pi 与 Pi Web（`npm install -g --ignore-scripts`）
6. 修补 `node-pty` 的 `binding.gyp`（去掉 `'-lutil'`）并用 `node-gyp rebuild` 编译，随后冒烟测试
7. 验证 `pi` / `pi-web` / `rg` / `fd`，输出使用说明

## 常见问题

- **node-pty 编译失败**：查看编译日志 `$PREFIX/tmp/pi-pty-build.log`。Pi Web 仍可启动，只是网页终端功能可能不可用；重新运行本脚本即可重试。
- **报错 `$'\r': command not found`**：文件在 Windows 上编辑后换行符变成了 CRLF，执行 `pkg install dos2unix && dos2unix scripts/install-pi-and-pi-web.sh`。
- **首次启动 Pi Web**：Next.js 在 Android 上没有原生 SWC 二进制，会自动从 npm 源下载 WASM 版编译器（`@next/swc-wasm-nodejs`），需要网络，之后会缓存。
- **升级**：直接再次运行本脚本（会自动重装最新版并重新编译 `node-pty`）。不要用 `npm update -g` 直接升级 pi-web，否则 `node-pty` 会因未打补丁而编译失败。
- **Node.js 版本过低**：先执行 `pkg upgrade`，或在 ZeroTermux 中切换到较新的软件源。

## 目录结构

```text
.
├── .gitattributes
├── .gitignore
├── LICENSE
├── README.md
└── scripts/
    └── install-pi-and-pi-web.sh
```

## License

[MIT](./LICENSE)
