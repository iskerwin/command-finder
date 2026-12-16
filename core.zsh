# command-finder/core.zsh

(( ${+CF_HISTORY_ONLY_MAX} )) || typeset -gi CF_HISTORY_ONLY_MAX=50

# Merge all sources; command_finder sorts them per view
# Output: score \t order \t key \t type \t name \t desc \t detail \t file \t line \t uses \t insert \t kind \t group \t status \t keywords
# - kind: the view of a catalog line set by "# @kind:" (empty: Commands); detail of a catalog line is its @help lines
# - group, status: a catalog line's "# @group:" tag and "# @status:" command
# - CF_SOURCES entries (sources/feed.zsh) are catalog lines too: view is their kind; keywords are searched, not shown
# - score: frecency from the selection history, 0 if never selected; order: alias 1 / function 2 / command 3 / history 4
# - key: lowercase name; key notes such as Ctrl-] get a ~ prefix so they sort last in their group;
#   @kind lines get ~~<sequence>, keeping their catalog order
# - history entries that match no alias/function/command (e.g. with arguments) are listed separately, at most CF_HISTORY_ONLY_MAX
# - a catalog line that inserts exactly an alias or function name is a duplicate and is skipped
cf::collect() {
  setopt localoptions extendedglob
  zmodload -F zsh/datetime b:strftime
  local -A score uses known
  local -i seq=0
  local -A order=( alias 1 function 2 command 3 history 4 )
  local n s c l d t name desc detail file line kind group cmd words ins key

  cf::history_scores | while IFS=$CF_SEP read -r n s c l; do
    score[$n]=$s
    if (( l )); then
      strftime -s d '%Y-%m-%d' $l
      uses[$n]="selected ${c}× · last $d"
    else
      uses[$n]="selected ${c}×"
    fi
  done

  {
    { cf::source_alias; cf::source_function; cf::source_command; cf::source_feed } |
    while IFS=$CF_SEP read -r t name desc detail file line kind group cmd words; do
      case $t in
        command)
          # Insert up to a [ or < placeholder (preceded by whitespace, so 'ether[20:2]' is kept); leave a space if arguments were cut
          ins=${name%%[[:space:]]##[\[<]*}
          (( $+known[$ins] )) && continue
          [[ $ins != $name ]] && ins+=' '
          ;;
        function)
          ins=$name
          if [[ -n ${CF_FUNCTION_VIEW_FILES-} && $file =~ $CF_FUNCTION_VIEW_FILES ]]; then
            kind=${CF_FUNCTION_VIEW-}
          fi
          [[ $detail == "$name "* ]] && ins+=' '
          ;;
        *) ins=$name ;;
      esac
      known[$name]=1
      key=${(L)name}
      [[ $name == Ctrl-* ]] && key="~$key"
      # lines under "# @kind:" keep their catalog order (the catalog groups them), after the other commands
      [[ $t == command && -n $kind ]] && key="~~${(l:6::0:)$(( ++seq ))}"
      print -r -- "${score[$name]:-0}"$'\t'"$order[$t]"$'\t'"$key"$'\t'"$t"$'\t'"$name"$'\t'"$desc"$'\t'"$detail"$'\t'"$file"$'\t'"$line"$'\t'"$uses[$name]"$'\t'"$ins"$'\t'"$kind"$'\t'"$group"$'\t'"$cmd"$'\t'"$words"
    done

    for n in ${(k)score}; do
      (( $+known[$n] )) && continue
      print -r -- "$score[$n]"$'\t'4$'\t'"${(L)n}"$'\t'history$'\t'"$n"$'\t\t\t\t\t'"$uses[$n]"$'\t'"$n"$'\t\t\t\t'
    done | sort -t $'\t' -k1,1gr | head -n $CF_HISTORY_ONLY_MAX
  }
}

# List only the commands with one prefix, e.g. for a `net` entry point. Usage: cf::group <prefix> [keywords...]
cf::group() {
  # Prefix the keywords (net port → net-port) so name matches rank above description matches
  local q="${(j: :)@[2,-1]}"
  local CF_GROUP=$1 CF_QUERY=${q:+$1-$q}
  command_finder
}

# List only the catalog lines tagged "# @group: <tag>", e.g. the tools of one repo. Usage: cf::tag [--run] <tag> [keywords...]
# --run: Enter runs the selection, for a launcher started outside the line editor (an insert would be lost there)
cf::tag() {
  local run=''
  [[ ${1-} == --run ]] && { run=1; shift }
  [[ -n ${1-} ]] || { _ui_usage cf::tag '[--run] <tag> [keywords...]'; return 2; }
  local CF_TAG=$1 CF_RUN=$run CF_QUERY="${(j: :)@[2,-1]}"
  command_finder
}

command_finder() {
  emulate -L zsh
  if [[ ${1-} == (-h|--help) ]]; then
    _ui_usage command_finder '[keywords...]'
    print -r -- '  Pick an alias, documented function or catalog command; the keywords start the search.'
    print -r -- '  Enter insert · ^X run · Tab open · ^E expand · ^Y copy · ^S next view · Alt-1…9 jump to a view · ^R history · ^O source · ^/ preview'
    print -r -- '  cf-doctor checks the setup.'
    return 0
  fi
  # Keywords start the search (cf::group sets its own CF_QUERY)
  local CF_QUERY=${CF_QUERY-${*}}

  # $WIDGET only exists inside a zle widget; when run as a command, use print -z
  local -i in_zle=${+WIDGET}
  if (( in_zle )); then
    if [[ -z ${CF_GROUP-}${CF_TAG-}$CF_QUERY ]] && cf::context; then
      zle reset-prompt
      return 0
    fi
    zle -R "  loading..."
  fi

  # One list per view, view-<name>; Ctrl-S / Ctrl-R / Alt-<n> reload the matching file
  # All: aliases, functions and commands (not history-only entries); History: every selected entry;
  # Aliases / Functions / Commands by type, then one view per "# @kind:" in catalog order. Empty views are left out.
  local dir t k result
  local -a views kinds
  local map='' effect=''
  local -a home
  dir=$(mktemp -d) || return 1
  {
  if (( $#CF_SOURCES && $+commands[jq] )); then
    cf::feed_raw > $dir/feed
    local CF_FEED=$dir/feed
    [[ -z ${CF_GROUP-}${CF_TAG-} ]] && cf::map_read $dir && map=1
  fi
  cf::collect > $dir/rows || { _ui_err 'cannot read the command catalog'; return 1; }
  # cf::group keeps only the <prefix>-* entries
  if [[ -n ${CF_GROUP-} ]]; then
    $CF_AWK -F '\t' -v p="$CF_GROUP-" 'index($5, p) == 1' $dir/rows > $dir/group
    command mv -f $dir/group $dir/rows
  fi
  # cf::tag keeps only the lines with that @group
  if [[ -n ${CF_TAG-} ]]; then
    $CF_AWK -F '\t' -v t="$CF_TAG" '$13 == t' $dir/rows > $dir/group
    command mv -f $dir/group $dir/rows
  fi
  # all: grouped alias → function → command, by name within a group (so git-* / net-* stay together)
  # history: selected entries by frecency, ties by type and name
  $CF_AWK -F '\t' '$4 != "history"' $dir/rows |
    LC_ALL=C sort -s -t $'\t' -k2,2n -k3,3 | cut -f4- | cf::render > $dir/view-All
  $CF_AWK -F '\t' '$10 != ""' $dir/rows |
    LC_ALL=C sort -s -t $'\t' -k1,1gr -k2,2n -k3,3 | cut -f4- | cf::render uses > $dir/view-History
  $CF_AWK -F '\t' '$1 == "alias"' $dir/view-All > $dir/view-Aliases
  $CF_AWK -F '\t' '$1 == "function"' $dir/view-All > $dir/view-Functions
  $CF_AWK -F '\t' '$1 == "command" && $9 == ""' $dir/view-All > $dir/view-Commands
  # kinds in the order their first entry appears in the catalogs
  kinds=( ${(u)${(f)"$($CF_AWK -F '\t' '$4 == "command" && $12 != "" { print $12 }' $dir/rows)"}} )
  if [[ -n ${CF_FUNCTION_VIEW-} ]] && (( ! ${kinds[(Ie)$CF_FUNCTION_VIEW]} )); then
    kinds+=( "$CF_FUNCTION_VIEW" )
  fi
  for k in $kinds; do
    [[ $k == (All|Aliases|Functions|Commands|History) ]] && continue
    $CF_AWK -F '\t' -v k=$k '$9 == k' $dir/view-All > $dir/view-$k
  done
  views=( All )
  for k in Aliases Functions Commands $kinds History; do
    [[ -s $dir/view-$k && ${views[(Ie)$k]} == 0 ]] && views+=( $k )
  done
  (( ${views[(Ie)History]} )) || views+=( History )

  if [[ -n $map ]]; then
    cf::map_views $dir
    home=( $reply )
    local CF_HOME=$#home
  fi
  result=$(cf::fzf $dir $home $views < $dir/view-All)
  if [[ -n ${CF_RUN_READ_ONLY-} && -s $dir/nodes ]]; then
    effect=$($CF_AWK -F '\t' -v c="${${"${(@ps:\t:)${${(@f)result}[2]}}"[8]}% }" '$1 == "e" && $2 == c { print $3; exit }' $dir/nodes)
  fi
  } always {
    command rm -rf -- "$dir"
  }

  # fzf --expect output: line 1 is the key, line 2 the selection
  local -a lines=( "${(@f)result}" )
  local key=$lines[1]
  local -a f=( "${(@ps:\t:)lines[2]}" )   # quotes + @ keep empty fields
  local type=$f[1] name=$f[2] detail=$f[4] cmd=$f[8]

  if [[ -z $name ]]; then
    (( in_zle )) && zle reset-prompt
    return 0
  fi

  # cf::tag --run: Enter runs, unless arguments were cut from the entry (it would run without them)
  [[ -n ${CF_RUN-} && -z $key && $cmd != *' ' ]] && key=ctrl-x

  # CF_RUN_READ_ONLY: only what is known to change nothing, with nothing left to type, is run
  [[ -n ${CF_RUN_READ_ONLY-} && $key == ctrl-x && ( $effect != read || $cmd == *' ' ) ]] && key=''

  # alias: Ctrl-E inserts / Ctrl-Y copies the expansion
  [[ $type == alias && $key == ctrl-[ey] ]] && cmd=$detail

  if [[ $key == ctrl-y ]]; then
    cf::copy "${cmd% }"
    (( in_zle )) && zle reset-prompt
    return 0
  fi

  # a tool or an option is a step on the way to a command, not a selection
  [[ $type == (tool|option) ]] || cf::history_add "$name" || _ui_warn 'cannot record the selection history'

  if [[ $key == ctrl-x ]]; then
    # Run: replace the command line and accept it
    if (( in_zle )); then
      BUFFER=${cmd% }
      zle accept-line
    else
      print -s -- "${cmd% }"
      eval "${cmd% }"
    fi
  elif (( in_zle )); then
    LBUFFER+=$cmd
    zle reset-prompt
  elif [[ -n ${CF_RUN-} ]]; then
    # started by a program in its own shell: print -z would be lost when that shell exits,
    # so the next prompt of this terminal takes the command (cf::take_handoff)
    cf::handoff "$cmd"
  else
    print -z -- "$cmd"
  fi
}

# The file the next prompt of this terminal reads the handed-off command from
cf::handoff_file() {
  print -r -- "${XDG_STATE_HOME:-$HOME/.local/state}/command-finder/handoff-${${TTY:-none}//\//_}"
}

# Leave a command for the next prompt of this terminal; without a terminal, print it
cf::handoff() {
  if [[ -z ${TTY-} ]]; then
    print -r -- "$1"
    return
  fi
  local f=$(cf::handoff_file)
  mkdir -p -- ${f:h} && print -rn -- "$1" > $f || { _ui_err 'cannot hand the command to the prompt'; print -r -- "$1"; }
}

# precmd hook: put a handed-off command on the command line (never runs it)
cf::take_handoff() {
  local f=$(cf::handoff_file)
  [[ -f $f ]] || return 0
  local cmd=$(<$f)
  command rm -f -- $f
  [[ -n $cmd ]] && print -z -- "$cmd"
}
