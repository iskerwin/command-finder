# command-finder

English | [简体中文](README.zh-CN.md)

A zsh plugin that turns your own aliases, functions and documented commands into a searchable fzf picker. Press `Ctrl-G`, type a few letters, and insert, run or copy the command.

![command-finder](img/command-finder.png)

- **Aliases** defined in your config files, with their trailing comment as the description
- **Functions** with a `# @desc:` / `# @usage:` comment above them
- **Catalog lines**: comment lines such as `# git log --oneline -20   # Show the last 20 commits`, for subcommands and common invocations
- **History**: what you pick is remembered and ranked by frecency

## Requirements

- zsh 5.8+
- [fzf](https://github.com/junegunn/fzf) 0.58+
- Optional: [jq](https://jqlang.org) to read `CF_SOURCES`, [bat](https://github.com/sharkdp/bat) (or Debian's `batcat`) for highlighted previews, a [Nerd Font](https://www.nerdfonts.com/) for the type icons

Without fzf the plugin loads nothing and says so when the shell starts; without bat the preview is plain text.

Run `cf-doctor` to check everything at once: zsh and fzf versions, bat, the clipboard and editor it will use, each `CF_PATHS` and `CF_SOURCES` entry and how many entries it found, whether the key still opens the picker, and the history file. It is defined even when fzf is missing, and exits non-zero when something required is.

## Install

**Homebrew**

```sh
brew install iskerwin/tap/command-finder
echo 'source "$(brew --prefix)/share/command-finder/command-finder.plugin.zsh"' >> ~/.zshrc
```

**[zap](https://github.com/zap-zsh/zap)**

```zsh
plug "iskerwin/command-finder"
```

**Manual**

```sh
git clone https://github.com/iskerwin/command-finder ~/.local/share/command-finder
echo 'source ~/.local/share/command-finder/command-finder.plugin.zsh' >> ~/.zshrc
```

Any plugin manager that sources `*.plugin.zsh` (antidote, zinit, sheldon, Oh My Zsh custom plugins) works the same way.

### Load order

- Set the `CF_*` variables (below) first.
- Choose your keymap (`bindkey -v` / `-e`) before loading it: `Ctrl-G` is bound in the current keymap.
- Load it before plugins that wrap widgets (zsh-syntax-highlighting, fast-syntax-highlighting), so they cover `Ctrl-G` too.
- With zsh-remote, load it after zsh-remote and add `$ZSH_REMOTE_DIR` to `CF_PATHS` to list its commands. zsh-ui can load anywhere.

```zsh
plug "iskerwin/zsh-ui"                      # 1. anywhere; first is simplest
plug "zap-zsh/supercharge"                  # 2. compinit (or your own compinit call)
plug "iskerwin/zsh-remote"                  # 3. after compinit
CF_PATHS=( ~/.zshrc ~/.config/zsh ${ZSH_REMOTE_DIR-} )
plug "iskerwin/command-finder"              # 4. after zsh-remote, so CF_PATHS can list its commands
plug "zsh-users/zsh-syntax-highlighting"    # 5. widget-wrapping plugins last
```

## Usage

| Key | Action |
|---|---|
| `Ctrl-G` | Open the picker (also `command_finder`; many people add `alias cf=command_finder`) |
| `Enter` | Insert into the command line |
| `Ctrl-X` | Run it |
| `Ctrl-E` | Insert an alias's expansion instead of its name |
| `Ctrl-Y` | Copy (an alias copies its expansion) |
| `Ctrl-S` | Next view: All → Aliases → Functions → Commands → one view per `@kind`; with a [map of tools](#a-map-of-tools), to the map and back |
| `Alt-1`…`Alt-9` | Jump to the n-th view (the subscript number on its tab) |
| `Ctrl-R` | Toggle the History view |
| `Ctrl-O` | Open the definition (or a catalog line's `@source`) in `$VISUAL` / `$EDITOR` |
| `Ctrl-/` | Toggle the preview |
| `Tab` | With a [map of tools](#a-map-of-tools): open the tool, then the command |
| `Alt-←` / `Alt-B` / `Backspace` with nothing typed | With a map: go back |

`command_finder <keywords>` opens the picker with the keywords already typed; `command_finder -h` prints the keys.

The All view is grouped alias → function → command and sorted by name within each group; lines under an `@kind` come last, in catalog order. The History view is sorted by frecency. Views with no entries are left out.

`cf-doctor` checks the setup (see [Requirements](#requirements)).

`cf::group <prefix> [keywords...]` opens the picker with only the `<prefix>-*` commands, which makes an easy entry point for a family of functions:

```zsh
# @desc: Network tools
# @usage: net [keywords...]
net() { cf::group net "$@"; }
```

`cf::tag [--run] <tag> [keywords...]` does the same for the catalog lines tagged `# @group: <tag>` (see below), whatever their names, for example the tools of one repo. With `--run`, Enter runs the selection instead of inserting it: use it when the picker is started by a program outside the line editor, in a shell of its own. There an insert would be lost with that shell, so Ctrl-E, and Enter on an entry whose arguments were cut (`tidy apply <plan>`), hand the command to the next prompt of the same terminal instead: the plugin's precmd hook puts it on the command line without running it.

## Writing entries

```zsh
alias gl='git log --oneline -20'          # Show the last 20 commits

# @desc: Create a directory and cd into it
# @usage: mkcd <dir>
mkcd() { mkdir -p -- "$1" && cd -- "$1"; }

# docker compose logs -f <service>         # Follow a service's logs
```

Functions starting with `_` or containing `::` are treated as internal and never listed. Catalog lines need at least two spaces before the second `#`; the inserted text stops at the first ` <` or ` [` placeholder.

### Catalogs with views

Comment directives let a catalog list more than shell commands, for example one that another tool writes:

```zsh
# @kind: Tools
# mytool export <in> <out>                 # Export a sheet
# @source: ~/src/mytool/cli.py:42
# @help: usage: mytool export [-h] in out
# @help: Writes a new file; never overwrites
# @group: mytools
# @status: mytool status
```

- `# @kind: <Name>` puts the catalog lines below it in this file in their own view, a tab after Commands, kept in catalog order; `# @kind:` ends it.
- `# @source: <path>[:line]` after a catalog line is what `Ctrl-O` opens and the preview names.
- `# @help: <text>` after a catalog line adds a line to its preview under `[usage]`; repeat it for more.
- `# @group: <tag>` after a catalog line tags it for `cf::tag <tag>`.
- `# @status: <command>` after a catalog line runs the command in the preview and shows its output under `[now]`. It runs each time the line is highlighted, so it must be fast.

A blank or any other line ends the entry, so later directives do not attach to it.

### Entries from other programs

A program that knows what it offers can hand command-finder its entries as JSON Lines instead of writing a catalog. Each entry of `CF_SOURCES` is a file to read, or a command whose output is read (split like shell words, not evaluated); it runs each time the picker opens, so a program that is slow to answer should write a file and name the file here. Each line is one entry:

```json
{"name": "mytool export <in> <out>", "desc": "Export a sheet", "view": "Tools", "keywords": ["sheet", "xlsx"], "help": ["usage: mytool export [-h] in out", "Writes a new file; never overwrites"], "source": "~/src/mytool/cli.py:42", "group": "mytools", "status": "mytool status"}
```

- `name` is required: what is listed and inserted, cut at the first ` <` or ` [` placeholder as for catalog lines.
- `view` is the tab, like `@kind` (none: Commands); `help` is a list of lines or one string with `\n`; `source`, `group` and `status` work as their directives do.
- `keywords` find the entry in the search without being shown.
- Lines that are not a JSON object with a name are skipped, and unknown fields are ignored. Reading them needs [jq](https://jqlang.org); `cf-doctor` checks each source.

### A map of tools

With many entries, a feed can also say which tool each one belongs to. The picker still opens on the list of everything; Ctrl-S changes to the map and back. The map has one line per tool, grouped by domain, with a tab for each domain; Tab goes into a tool, then into a command and its options. In both, `Alt-<n>` goes to the other tabs, and typed text searches the tools and everything in them.

```json
{"type": "tool", "domain": "Work", "name": "bills", "title": "Expenses", "desc": "sort, pack", "insert": "bills ", "members": ["bills sort", "bills pack"], "keywords": ["invoice"]}
{"type": "map", "home": "All tools", "other": "Shortcuts", "words": ["expenses"], "synonyms": [["pack", "zip"]], "stop": ["how to"]}
```

- `members` are the names of entries, functions or aliases, in the order Tab lists them. `covers` are owned too, but only found by typing. `insert` is what Enter puts on the command line; without it Enter goes into the tool. `help` and `source` work as for entries.
- An entry with `under` (a command's `path`) is listed inside that command. `{"type": "keywords", "name": "net-ip", "keywords": ["address"]}` adds search words to a function or alias.
- What no tool has goes into the `other` tab. Without `tool` lines the picker has only the lists by type.
- Text in a language without spaces is cut into the `words` (longest first), `synonyms` stand in for each other and `stop` words are dropped, so word order does not matter.
- `intent` in the `map` line lists words that say what is wanted: `{"only": ["只"], "without": ["不"], "look": ["看"], "find": ["找"], "finder": "tidy find"}`. `only` and `without` are read with the word after them, the way a description would say it (「只打包」 finds the command that only packs). `look` and `find` put entries whose `effect` changes something lower; `find` puts the `finder` first.

Set `CF_RUN_READ_ONLY=1` to let Ctrl-X run only what is known to change nothing: entries with `"effect": "read"` and the names a tool lists in `reads`, with no argument left to type. Anything else goes on the command line instead.

### Contextual editing

When a file in `CF_SOURCES` provides `path` (a literal command path), `parent` (empty for the root) and
`options` (an array of objects with `flag`, `value` and `desc`), Ctrl-G on a command line shows its children or
unused flags. A trailing hyphen browses a command family. Enter edits the line. Esc preserves it. In a pipeline
or in the middle of a line the picker is read-only. Clear the line for global search.

Set `CF_HELP_KEY='^[h'` before loading to display cached help with Alt-H. Other commands retain the previous binding.
Use `CF_FUNCTION_VIEW_FILES` (a path regex) and `CF_FUNCTION_VIEW` (a tab name) to show matching functions in a second view.

## Configuration

Set these before sourcing the plugin.

| Variable | Default | Meaning |
|---|---|---|
| `CF_PATHS` | `~/.zshrc` `~/.config/zsh` | Files and directories to scan (directories: every `*.zsh` below them); `cf-doctor` is always listed |
| `CF_SOURCES` | empty | JSONL files or commands that supply entries (see above); needs jq |
| `CF_RUN_READ_ONLY` | empty | `1`: Ctrl-X runs only what is declared read-only (see above) |
| `CF_FUNCTION_ALL` | empty | awk regex of file paths whose public functions are listed even without `@desc` |
| `CF_BINDKEY` | `^G` | Key that opens the picker; empty binds nothing |
| `CF_HISTORY_MAX` | `1000` | Selections kept in `${XDG_STATE_HOME:-~/.local/state}/command-finder/history` |
| `CF_HISTORY_ONLY_MAX` | `50` | History entries shown that match no alias, function or catalog line |

Install [zsh-ui](https://github.com/iskerwin/zsh-ui) to give command-finder the same TUI-style look as your other tools (as in the screenshot); without it, command-finder uses a plain built-in look. Copying uses `clip-copy` when available, then `pbcopy`, `wl-copy`, `xclip`, `xsel`, and finally OSC 52.

## Development

```sh
zsh -f tests.zsh
```

CI also checks that `lib/ui-fallback.zsh` is an unchanged copy of the latest [zsh-ui](https://github.com/iskerwin/zsh-ui) release.

## License

[MIT](LICENSE)
