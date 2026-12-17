# command-finder

[English](README.md) | 简体中文

一个 zsh 插件，把你自己的 alias、函数和写了说明的命令变成可搜索的 fzf 选择器。按 `Ctrl-G`，输入几个字母，就能插入、执行或复制命令。

![command-finder](img/command-finder.png)

- **Alias**：配置文件中定义的 alias，行尾注释作为说明
- **函数**：上方带 `# @desc:` / `# @usage:` 注释的函数
- **目录行**：形如 `# git log --oneline -20   # Show the last 20 commits` 的注释行，用来记录子命令和常用写法
- **历史**：选过的命令会被记住，按热度（frecency）排序

## 依赖

- zsh 5.8+
- [fzf](https://github.com/junegunn/fzf) 0.58+
- 可选：[jq](https://jqlang.org) 用于读取 `CF_SOURCES`，[bat](https://github.com/sharkdp/bat)（或 Debian 的 `batcat`）用于高亮预览，[Nerd Font](https://www.nerdfonts.com/) 用于类型图标

没有 fzf 时插件什么都不加载，并在 shell 启动时说明；没有 bat 时预览为纯文本。

运行 `cf-doctor` 一次检查全部：zsh 和 fzf 版本、bat、将使用的剪贴板和编辑器、`CF_PATHS` 和 `CF_SOURCES` 每一项及找到的条目数、快捷键是否仍能打开选择器，以及历史文件。即使缺少 fzf 它也会被定义；缺少必需项时以非零状态退出。

## 安装

**Homebrew**

```sh
brew install iskerwin/tap/command-finder
echo 'source "$(brew --prefix)/share/command-finder/command-finder.plugin.zsh"' >> ~/.zshrc
```

**[zap](https://github.com/zap-zsh/zap)**

```zsh
plug "iskerwin/command-finder"
```

**手动**

```sh
git clone https://github.com/iskerwin/command-finder ~/.local/share/command-finder
echo 'source ~/.local/share/command-finder/command-finder.plugin.zsh' >> ~/.zshrc
```

任何会 source `*.plugin.zsh` 的插件管理器（antidote、zinit、sheldon、Oh My Zsh 自定义插件）用法相同。

### 加载顺序

- 先设置 `CF_*` 变量（见下文）。
- 加载前先选好键位模式（`bindkey -v` / `-e`）：`Ctrl-G` 绑定在当前键位模式中。
- 在会包装 widget 的插件（zsh-syntax-highlighting、fast-syntax-highlighting）之前加载，让它们也覆盖 `Ctrl-G`。
- 与 zsh-remote 一起用时，在 zsh-remote 之后加载，并把 `$ZSH_REMOTE_DIR` 加进 `CF_PATHS` 以列出它的命令。zsh-ui 放在哪里都行。

```zsh
plug "iskerwin/zsh-ui"                      # 1. 任意位置；放最前最简单
plug "zap-zsh/supercharge"                  # 2. compinit（或你自己的 compinit 调用）
plug "iskerwin/zsh-remote"                  # 3. 在 compinit 之后
CF_PATHS=( ~/.zshrc ~/.config/zsh ${ZSH_REMOTE_DIR-} )
plug "iskerwin/command-finder"              # 4. 在 zsh-remote 之后，CF_PATHS 才能列出它的命令
plug "zsh-users/zsh-syntax-highlighting"    # 5. 包装 widget 的插件放最后
```

## 使用

| 按键 | 作用 |
|---|---|
| `Ctrl-G` | 打开选择器（也可以用 `command_finder`；很多人加上 `alias cf=command_finder`） |
| `Enter` | 插入到命令行 |
| `Ctrl-X` | 直接执行 |
| `Ctrl-E` | 插入 alias 展开后的内容而不是名字 |
| `Ctrl-Y` | 复制（alias 复制展开后的内容） |
| `Ctrl-S` | 下一个视图：All → Aliases → Functions → Commands → 每个 `@kind` 一个视图；有[工具地图](#工具地图)时在列表和地图之间切换 |
| `Alt-1`…`Alt-9` | 跳到第 n 个视图（标签上的下标数字） |
| `Ctrl-R` | 切换到 History 视图 |
| `Ctrl-O` | 在 `$VISUAL` / `$EDITOR` 中打开定义处（目录行有 `@source` 时打开它） |
| `Ctrl-/` | 显示或隐藏预览 |
| `Tab` | 有[工具地图](#工具地图)时：展开工具，再展开命令 |
| `Alt-←` / `Alt-B` / 没有输入时按 `Backspace` | 有工具地图时：返回上一层 |

`command_finder <关键词>` 打开时已填好搜索词；`command_finder -h` 列出按键。

All 视图按 alias → 函数 → 命令分组，组内按名字排序；`@kind` 下的目录行排在最后，保持目录里的顺序。History 视图按热度排序。没有条目的视图不显示。

`cf-doctor` 检查环境（见[依赖](#依赖)）。

`cf::group <前缀> [关键词...]` 打开只含 `<前缀>-*` 命令的选择器，很适合作为一组函数的入口：

```zsh
# @desc: Network tools
# @usage: net [keywords...]
net() { cf::group net "$@"; }
```

`cf::tag [--run] <标签> [关键词...]` 同理，只列出带 `# @group: <标签>` 的目录行（见下文），不管名字是什么，比如同一个仓库的工具。加 `--run` 时回车直接运行所选，而不是插入：适合由行编辑器以外的程序打开选择器的场合，那里插入的命令会丢失。

## 编写条目

```zsh
alias gl='git log --oneline -20'          # Show the last 20 commits

# @desc: Create a directory and cd into it
# @usage: mkcd <dir>
mkcd() { mkdir -p -- "$1" && cd -- "$1"; }

# docker compose logs -f <service>         # Follow a service's logs
```

以 `_` 开头或包含 `::` 的函数视为内部函数，从不列出。目录行在第二个 `#` 前至少要有两个空格；插入的文本到第一个 ` <` 或 ` [` 占位符为止。

### 带视图的目录

这些注释指令让目录能列出 shell 命令以外的东西，比如由其他工具生成的目录：

```zsh
# @kind: Tools
# mytool export <in> <out>                 # Export a sheet
# @source: ~/src/mytool/cli.py:42
# @help: usage: mytool export [-h] in out
# @help: Writes a new file; never overwrites
# @group: mytools
# @status: mytool status
```

- `# @kind: <名字>`：本文件中它下面的目录行单独成一个视图（排在 Commands 之后的标签），保持目录里的顺序；`# @kind:` 结束。
- `# @source: <路径>[:行号]`：写在目录行之后，`Ctrl-O` 打开它，预览里也显示它。
- `# @help: <文字>`：写在目录行之后，在预览的 `[usage]` 下加一行；多行就写多次。
- `# @group: <标签>`：写在目录行之后，给它打上标签，供 `cf::tag <标签>` 使用。
- `# @status: <命令>`：写在目录行之后，预览时运行这个命令，把输出显示在 `[now]` 下。每次选中这一行都会运行，所以必须很快。

空行或其他任何行都会结束这一条，之后的指令不再附到它上面。

### 由其他程序提供的条目

知道自己能做什么的程序，可以把条目写成 JSON Lines 交给 command-finder，不必写目录行。`CF_SOURCES` 的每一项是一个要读的文件，或一个命令（按 shell 词切分，不经 eval），读它的输出；每次打开选择器都会运行，回答慢的程序应写成文件，在这里填文件。每行一条：

```json
{"name": "mytool export <in> <out>", "desc": "Export a sheet", "view": "Tools", "keywords": ["sheet", "xlsx"], "help": ["usage: mytool export [-h] in out", "Writes a new file; never overwrites"], "source": "~/src/mytool/cli.py:42", "group": "mytools", "status": "mytool status"}
```

- `name` 必填：列出并插入的文字，和目录行一样在第一个 ` <` 或 ` [` 占位符处截断。
- `view` 是标签，同 `@kind`（不写就在 Commands）；`help` 是多行组成的列表，或一个用 `\n` 分行的字符串；`source`、`group`、`status` 和同名指令一样。
- `keywords` 能搜到这一条，但不显示。
- 不是带 name 的 JSON 对象的行会跳过，不认识的字段忽略。读取需要 [jq](https://jqlang.org)；`cf-doctor` 会逐项检查。

### 工具地图

条目多时，可以再说明每一条属于哪个工具。选择器打开时仍是全部条目的列表，按 Ctrl-S 切换到地图，再按一次回来。地图里一个工具一行，按领域排列，每个领域一个标签；Tab 展开工具，再展开命令和选项。两边都用 `Alt-<n>` 换标签，输入文字时都会搜索工具和它们下面的命令。

```json
{"type": "tool", "domain": "Work", "name": "bills", "title": "Expenses", "desc": "sort, pack", "insert": "bills ", "members": ["bills sort", "bills pack"], "keywords": ["invoice"]}
{"type": "map", "home": "All tools", "other": "Shortcuts", "words": ["expenses"], "synonyms": [["pack", "zip"]], "stop": ["how to"]}
```

- `members` 是条目、函数或 alias 的名字，Tab 按这个顺序列出；`covers` 也属于这个工具，但只能搜到。`insert` 是回车填入的内容，不写时回车就是展开。`help`、`source` 和条目的一样。
- 条目写了 `under`（某个命令的 `path`）时，列在那个命令里面。`{"type": "keywords", "name": "net-ip", "keywords": ["address"]}` 给函数或 alias 补搜索词。
- 不属于任何工具的放在 `other` 标签。没有 `tool` 行时，只有按类型的列表。
- 中文等不用空格分词的文字，按 `words` 取最长的词切开；`synonyms` 里的词可以互相代替，`stop` 里的词丢掉，所以词序不影响结果。
- `map` 行的 `intent` 列出表示意图的词：`{"only": ["只"], "without": ["不"], "look": ["看"], "find": ["找"], "finder": "tidy find"}`。`only`、`without` 和后面的词连起来，按说明里的写法找（「只打包」先找只打包的命令）；`look`、`find` 让 `effect` 会改东西的条目靠后，`find` 还把 `finder` 排在最前。

设 `CF_RUN_READ_ONLY=1` 后，Ctrl-X 只直接运行确定不改东西、也没有参数要填的：写了 `"effect": "read"` 的条目，和工具在 `reads` 里列出的名字。其余改为填到命令行。

### 在命令行里逐层选择

`CF_SOURCES` 的文件条目可以提供 `path`（完整命令）、`parent`（上级，根命令留空）和 `options`（每项含 `flag`、`value` 和 `desc`）。
输入命令后按 Ctrl-G，浏览下一层或未填的选项。以连字符结尾时浏览同前缀命令。回车填入，Esc 取消。
管道和光标位于行中时只预览。清空命令行后按 Ctrl-G 回到全局搜索。

加载前设置 `CF_HELP_KEY='^[h'` 可用 Alt-H 查看缓存帮助，其他命令保留原按键。
`CF_FUNCTION_VIEW_FILES` 指定路径正则，匹配的函数同时显示在 `CF_FUNCTION_VIEW` 指定的标签中。

## 配置

在 source 插件之前设置。

| 变量 | 默认值 | 含义 |
|---|---|---|
| `CF_PATHS` | `~/.zshrc` `~/.config/zsh` | 要扫描的文件和目录（目录：其下所有 `*.zsh`）；`cf-doctor` 总会列出 |
| `CF_FUNCTION_ALL` | 空 | 文件路径的 awk 正则，匹配文件中的公开函数即使没有 `@desc` 也会列出 |
| `CF_BINDKEY` | `^G` | 打开选择器的按键；为空则不绑定 |
| `CF_HISTORY_MAX` | `1000` | 在 `${XDG_STATE_HOME:-~/.local/state}/command-finder/history` 中保留的选择记录数 |
| `CF_SOURCES` | 空 | 提供条目的 JSONL 文件或命令（见上）；需要 jq |
| `CF_RUN_READ_ONLY` | 空 | `1`：Ctrl-X 只直接运行声明为只读的（见上） |
| `CF_HISTORY_ONLY_MAX` | `50` | 不匹配任何 alias、函数或目录行的历史条目最多显示多少条 |

安装 [zsh-ui](https://github.com/iskerwin/zsh-ui)，command-finder 就会和你的其他工具一样使用 TUI 风格（如截图所示）；没有它时使用朴素的内置样式。复制时依次尝试 `clip-copy`、`pbcopy`、`wl-copy`、`xclip`、`xsel`，最后用 OSC 52。

## 开发

```sh
zsh -f tests.zsh
```

CI 还会检查 `lib/ui-fallback.zsh` 与 [zsh-ui](https://github.com/iskerwin/zsh-ui) 最新版本的同名文件完全一致。

## 许可证

[MIT](LICENSE)
