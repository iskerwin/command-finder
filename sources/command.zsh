# command-finder/sources/command.zsh

# Catalog comment lines (a command, then an aligned comment with its description), for example:
#   # git log --oneline -20           # Show the last 20 commits
# Use them for subcommands and common invocations that are not aliases or functions.
#
# Directives, for catalogs that another tool writes or that list more than shell commands:
#   # @kind: Skills          the catalog lines below it in this file get their own view (tab); "# @kind:" ends it
#   # @source: <path>[:line] for the catalog line above: what Ctrl-O opens and the preview names
#   # @help: <text>          for the catalog line above: one preview line under [usage] (indentation kept); repeat for more
#   # @group: <tag>          for the catalog line above: cf::tag <tag> lists only the lines with this tag
#   # @status: <command>     for the catalog line above: the preview runs it and shows its output under [now];
#                            keep it fast, it runs each time the line is highlighted
#
# Output: command \x1f command \x1f description \x1f help \x1f file \x1f line \x1f kind \x1f group \x1f status
# help lines are joined with \x1e, since a row is one line
cf::source_command() {
  local -a files=( ${(f)"$(cf::files)"} )
  (( $#files )) || return 0

  $CF_AWK -v sep=$CF_SEP '
  function flush() {
    if (cmd != "")
      printf "command%s%s%s%s%s%s%s%s%s%s%s%s%s%s%s%s\n", sep, cmd, sep, desc, sep, help, sep, file, sep, line, sep, kind, sep, group, sep, status
    cmd = ""
  }
  function value(s) {
    sub(/^#[ \t]*@[a-z]+:[ \t]*/, "", s); sub(/[ \t]+$/, "", s)
    return s
  }

  FNR == 1 { flush(); kind = "" }

  /^#[ \t]*@kind:/ { flush(); kind = value($0); gsub(/[\/ \t]/, "-", kind); next }

  /^#[ \t]*@source:/ {
    if (cmd == "") next
    s = value($0)
    sub(/^~\//, ENVIRON["HOME"] "/", s)
    if (match(s, /:[0-9]+$/)) { file = substr(s, 1, RSTART - 1); line = substr(s, RSTART + 1) }
    else { file = s; line = 1 }
    next
  }

  /^#[ \t]*@group:/ { if (cmd != "") group = value($0); next }

  /^#[ \t]*@status:/ { if (cmd != "") status = value($0); next }

  /^#[ \t]*@help:/ {
    if (cmd == "") next
    # keep the indentation of the text: drop only the one space after the colon
    h = $0; sub(/^#[ \t]*@help: ?/, "", h); sub(/[ \t]+$/, "", h)
    help = help (help == "" ? "" : "\036") h
    next
  }

  /^#[ \t]+[^#═─ \t][^#]*[^# \t][ \t][ \t]+#[ \t]+[^ \t]/ {
    flush()
    match($0, /[ \t][ \t]+#[ \t]+/)
    cmd = substr($0, 2, RSTART - 2)
    sub(/^[ \t]+/, "", cmd); sub(/[ \t]+$/, "", cmd)
    desc = substr($0, RSTART + RLENGTH)
    sub(/[ \t]+$/, "", desc)
    help = ""; group = ""; status = ""; file = FILENAME; line = FNR
    next
  }

  # Anything else ends the entry: later directives do not attach to it
  { flush() }

  END { flush() }
  ' "${files[@]}"
}
