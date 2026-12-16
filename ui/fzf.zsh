# command-finder/ui/fzf.zsh

# 16 ANSI colors, so the list follows the terminal theme
# The list is written to files before fzf reads it, so it is always colored
typeset -gA CF_C=(
  reset  $'\e[0m'
  fg     $'\e[39m'
  purple $'\e[34m'
  pink   $'\e[35m'
  green  $'\e[32m'
  orange $'\e[33m'
  cyan   $'\e[36m'
  dim    $'\e[90m'
)
# Font Awesome icons, present in every Nerd Font
typeset -gA CF_ICON=( alias $'' function $'' command $'' history $'' )
typeset -gA CF_COLOR=( alias orange function green command cyan history purple )

# Second column: alias expansion or function usage; in the history view, selection count and last date
cf::render_col2() {
  if [[ $1 == uses ]]; then
    REPLY=$f[7]
    [[ $f[1] == history ]] && REPLY="History only · $REPLY"
  else case $f[1] in
    alias)    REPLY=$f[4] ;;
    function) REPLY=${${f[4]#$f[2]}# } ;;
    *)        REPLY='' ;;
  esac fi
}

# Truncate to $2 columns with …, then pad to the display width (CJK counts as 2)
cf::fit() {
  if (( ${(m)#1} > $2 )); then REPLY="${(mr:$2-1:)1}…"; else REPLY=${(mr:$2:)1}; fi
}

# Input: type \t name \t desc \t detail \t file \t line \t uses \t insert \t kind \t group \t status \t keywords (sorted)
# Output: the same fields + \t display
# Columns: icon · name · expansion/usage (dim) · description (last, truncated by fzf)
# fzf only searches display, which holds all three, so each of them is searchable; a name or expansion cut to fit
# its column is repeated in full (dim) at the end of the line, mostly off screen, so the cut part stays searchable;
# a CF_SOURCES entry's keywords go there too
# $1 = uses: history view, the second column shows the selection count and last date
cf::render() {
  local mode=$1
  local -a rows=( "${(@f)$(cat)}" ) f
  local -i wn=0 wd=0
  local r name col2 desc full
  # Column widths follow the longest value, capped; history entries can be long and do not set the name width
  for r in $rows; do
    f=( "${(@ps:\t:)r}" )
    cf::render_col2 $mode
    (( ${(m)#REPLY} > wd )) && wd=${(m)#REPLY}
    [[ $f[1] == history ]] && continue
    (( ${(m)#f[2]} > wn )) && wn=${(m)#f[2]}
  done
  (( wn > 20 )) && wn=20
  (( wn < 12 )) && wn=12
  (( wd > 32 )) && wd=32

  for r in $rows; do
    f=( "${(@ps:\t:)r}" )
    full=''
    cf::fit "$f[2]" $wn; name=$REPLY
    (( ${(m)#f[2]} > wn )) && full+="  $f[2]"
    cf::render_col2 $mode
    col2=''
    (( ${(m)#REPLY} > wd )) && full+="  $REPLY"
    # with the map the search reads the fields themselves (query.zsh), so the keywords need not be in the line
    [[ -n ${f[12]-} && -z ${map-} ]] && full+="  $f[12]"
    (( wd )) && { cf::fit "$REPLY" $wd; col2="  $CF_C[dim]$REPLY$CF_C[reset]"; }
    desc=${f[3]:+$CF_C[fg]$f[3]}
    [[ -z $desc && $f[1] == function ]] && desc="$CF_C[dim]No description"
    print -r -- "$r"$'\t'"$CF_C[$CF_COLOR[$f[1]]]$CF_ICON[$f[1]]$CF_C[reset]  $CF_C[fg]$name$CF_C[reset]$col2${desc:+  $desc$CF_C[reset]}${full:+  $CF_C[dim]$full$CF_C[reset]}"
  done
}

# Preview card: ▍name › type, source and selection history, description, [section] expansion/usage (highlighted by bat / batcat)
typeset -g CF_PREVIEW='
t={1}; name={2}; desc={3}; detail={4}; file={5}; line={6}; uses={7}; ins={8}; kind={9}; now={11}
R="\033[0m"; B="\033[1m"; BL="\033[34m"; M="\033[35m"; C="\033[36m"; G="\033[90m"
hl() { b=$(command -v bat || command -v batcat); if [ -n "$b" ]; then "$b" --language=zsh --style=plain --color=always --paging=never; else cat; fi | sed "s/^/  /"; }
section() { printf "\n${M}[%s]${R}\n" "$1"; }
case $t in
  tool) label=$kind ;; option) label="$kind" ;;
  alias) label=alias ;; function) label=function ;; command) label=${kind:-command} ;; *) label=history ;;
esac
printf "${BL}${B}▍%s${R} ${G}›${R} ${C}%s${R}\n" "$name" "$label"
[ -n "$file" ] && printf "  ${G}%s:%s${R}\n" "$(printf %s "$file" | sed "s|^$HOME|~|")" "$line"
[ -n "$uses" ] && printf "  ${G}%s${R}\n" "$uses"
[ -n "$desc" ] && printf "\n  %s\n" "$desc"
[ -n "$now" ] && { section now; sh -c "$now" 2>&1 | sed "s/^/  /"; }
case $t in
  alias)    section "expands to"; printf "%s\n" "$detail" | hl ;;
  function) [ -n "$detail" ] && { section usage; printf "%s\n" "$detail" | hl; } ;;
  tool)     printf "\n%s\n" "$detail" | tr "\036" "\n" | sed "s/^/  /" ;;
  option)   section inserts; printf "%s\n" "$ins" | hl ;;
  command)  [ -n "$detail" ] && { section usage; printf "%s\n" "$detail" | tr "\036" "\n" | sed "s/^/  /"; }
            section inserts; printf "%s\n" "$ins" | hl ;;
esac
'

# Ctrl-O: open the definition in an editor; files managed by chezmoi open their source file,
# otherwise the next apply would overwrite the edit
# Editor: $VISUAL / $EDITOR, else the first of zed, code, cursor, vi
typeset -g CF_OPEN='
f={5}; l={6}; [ -n "$f" ] || exit 0
s=$(chezmoi source-path "$f" 2>/dev/null) && [ -f "$s" ] && f=$s
ed=${VISUAL:-$EDITOR}
if [ -z "$ed" ]; then
  for c in zed code cursor vi; do command -v $c >/dev/null 2>&1 && { ed=$c; break; }; done
fi
case $ed in
  *code*|*cursor*) $ed -g "$f:$l" ;;
  *subl*|*zed*)    $ed "$f:$l" ;;
  *)               $ed +"$l" "$f" ;;
esac
'

# Keys of the map, into $reply: Tab opens a tool or a command, Alt-← (or Backspace with nothing typed) goes back,
# Enter opens a tool that has no command of its own, and typing searches the commands too
cf::map_keys() {
  local dir=$1 domain name
  local cur='"${FZF_PROMPT%% ❯*}"'
  while IFS=$'\t' read -r domain name _; do
    _ui_fzf_label grn " $CF_ICON[command]  $domain › $name"
    print -rn -- $REPLY > "$dir/label-$domain › $name"
  done < $dir/map-tools
  cf::query_script > $dir/query.zsh
  # What cf::drill needs, for the shell fzf starts
  { typeset -p CF_C CF_ICON CF_AWK CF_SEP; functions cf::drill _ui_fzf_label
    (( $+functions[_ui_palette] )) && functions _ui_palette
    print -r -- 'if [[ $2 == tool ]]; then REPLY=$3; [[ -s $1/view-$REPLY ]] || exit 0; [[ $5 == $3 ]] || print -rn -- "$5" > "$1/up-$3"; else cf::drill $1 "${4% }" "$5" || exit 0; fi
print -rn -- "clear-query+"; FZF_QUERY= sh $1/jump "$REPLY" $1'
  } > $dir/open.zsh
  # What is typed is answered by query.zsh, best first; fzf shows its answer as it is (--no-sort, an empty search)
  print -r -- 'if [ -n "$1" ]; then
  zsh -f "$3/query.zsh" "$3" "$2" "$1"
  printf "reload-sync(cat \"%s/found\")+search:" "$3"
else
  printf "reload-sync(cat \"%s/view-%s\")+search:" "$3" "$2"
fi' > $dir/change
  local open="zsh -f '$dir/open.zsh' '$dir' {1} {10} {8} $cur"
  local back="f='$dir'/up-$cur; [ -f \"\$f\" ] && { printf clear-query+; FZF_QUERY= sh '$dir/jump' \"\$(cat \"\$f\")\" '$dir'; }"
  reply=( --bind="tab:transform:$open" --bind="alt-left:transform:$back" --bind="alt-b:transform:$back"
          --bind="backward-eof:transform:$back"
          --bind="enter:transform:if [ {1} = tool ] && [ -z {8} ]; then $open; else echo accept; fi" )
  _ui_fzf_since 0.59 && reply+=( --bind="change:+transform:sh '$dir/change' {q} $cur '$dir'" --print-query )
  [[ -n ${CF_QUERY-} ]] && reply+=( --bind="start:+transform:sh '$dir/change' {q} $cur '$dir'" )
}

# The map's answer, from fzf's output with the query in front: the key and the line. A key pressed while fast typing is
# still being answered takes a line of the list before it; then the best match for what was typed is meant instead
cf::map_answer() {
  local dir=$1 view
  local -a out=( "${(@f)2}" )
  local q=$out[1] line=${out[3]-}
  if [[ -n $q ]]; then
    view=$(<$dir/asked)
    zsh -f $dir/query.zsh $dir "$view" "$q"
    if [[ -s $dir/found ]] && ! command grep -qxF -- "$line" $dir/found; then line=$(head -1 $dir/found); fi
  fi
  print -r -- "${out[2]-}"
  print -r -- "$line"
}

# $1: temporary directory with one list per view (view-<name>); the rest: the views, All first and History last
cf::fzf() {
  local dir=$1 v next
  local -a views=( "${@[2,-1]}" ) bar
  (( $#views )) || views=( All History )
  # With the map (cf::map_views) the first CF_HOME views are its tabs, a bar of their own; the picker opens on the lists by type
  local -i home=${CF_HOME:-0}
  local first=$views[home+1]
  # View tabs in the top border: one label per view, swapped together with the list
  # cf::group lists one prefix, cf::tag one tag: the title shows it, without tabs
  # The first nine tabs carry a subscript number: the n of the Alt-<n> that jumps to them.
  # When the bar is wider than the terminal (fzf would cut it), the title shrinks to its icon,
  # then the other tabs to their number (or first letter)
  local -i i j w=0 short=0
  local title=" $CF_ICON[command]  Command Finder"
  local -a tabs shown sub=( ₁ ₂ ₃ ₄ ₅ ₆ ₇ ₈ ₉ )
  local -i room=$(( ${COLUMNS:-80} - 8 )) from=1 to
  for (( i = 1; i <= $#views; i++ )); do
    if (( i == 1 || i == home + 1 )); then
      from=i to=$(( i <= home ? home : $#views )) w=0 short=0
      title=" $CF_ICON[command]  Command Finder"
      tabs=()
      for (( j = from; j <= to; j++ )); do tabs+=( "$views[j]${sub[j-from+1]-}" ); (( w += ${(m)#tabs[-1]} + 2 )); done
      if (( w + ${(m)#title} + 2 > room )); then title=" $CF_ICON[command] "; fi
      if (( w + ${(m)#title} + 2 > room )); then short=1; fi
    fi
    v=$views[i]
    if [[ -n ${CF_GROUP-}${CF_TAG-} ]]; then
      _ui_fzf_label grn " $CF_ICON[command]  ${CF_GROUP:-$CF_TAG}"
    else
      shown=( $tabs )
      if (( short )); then
        for (( j = from; j <= to; j++ )); do
          (( j == i )) || shown[j-from+1]=${sub[j-from+1]-${views[j][1]}}
        done
      fi
      _ui_fzf_tabs grn "$title" $shown[i-from+1] $shown
    fi
    print -rn -- "$REPLY" > $dir/label-$v
    # Ctrl-S goes to the next view, skipping History (Ctrl-R toggles it); from History it goes back to All
    # With the map it changes between the map and the lists, and Alt-<n> goes to the other tabs
    next=${views[i+1]-$first}
    if (( home )); then (( i <= home )) && next=$first || next=$views[1]; fi
    [[ $next == History || $v == History ]] && next=$first
    print -rn -- "$next" > $dir/next-$v
    print -rn -- $from > $dir/bar-$v
    print -rn -- "$v" > $dir/tab-$from-$(( i - from + 1 ))
  done
  # The prompt records the current view; jump <view> prints the fzf actions that switch to it
  # change-input-label goes last in the colon form, so the label needs no escaping
  # (❯ goes in as an argument: some sh printf builtins mangle multibyte text in the format)
  # With the map, what is typed is looked for again in the view jumped to
  print -r -- 'if [ -n "$FZF_QUERY" ] && [ -f "$2/change" ]; then
  zsh -f "$2/query.zsh" "$2" "$1" "$FZF_QUERY"; list=found
else list="view-$1"; fi
printf "change-prompt(%s %s )+reload(cat \"%s/%s\")+%schange-input-label:%s" "$1" "❯" "$2" "$list" "${FZF_QUERY:+search()+}" "$(cat "$2/label-$1")"' > $dir/jump
  local cur='"${FZF_PROMPT%% ❯*}"'
  local cycle="sh '$dir/jump' \"\$(cat '$dir'/next-$cur)\" '$dir'"
  local hist="case \"\$FZF_PROMPT\" in History*) n=$first ;; *) n=History ;; esac; sh '$dir/jump' \"\$n\" '$dir'"
  # Alt-<n> jumps to the n-th tab of the bar shown; a tool or a command opened with Tab has the bar of the map
  local -a jumps maps
  if (( home )); then
    cf::map_keys $dir
    maps=( $reply --ellipsis='' --no-sort )
  fi
  for (( i = 1; i <= ($#views - home > home ? $#views - home : home) && i <= 9; i++ )); do
    jumps+=( --bind="alt-${i}:transform:b=\$(cat '$dir'/bar-$cur 2>/dev/null); f='$dir'/tab-\${b:-1}-$i; [ -f \"\$f\" ] && sh '$dir/jump' \"\$(cat \"\$f\")\" '$dir'" )
  done
  if (( home )); then
    _ui_fzf_keys blu '⇥' Open '↵' Insert '⌥←' Back '^X' Run '^Y' Copy '^E' Expand '^S' Map '⌥1-9' Jump '^R' History
  else
    _ui_fzf_keys blu '↵' ${${CF_RUN:+Run}:-Insert} '^X' Run '^E' Expand '^Y' Copy '^S' View '⌥1-9' Jump '^R' History
  fi
  local keys=$REPLY
  _ui_fzf_keys cyn '^O' Source '^/' Hide
  local pkeys=$REPLY

  # Options newer than the minimum fzf 0.58
  local -a newer
  _ui_fzf_since 0.61 && newer+=( --ghost='name, description or expansion' )
  _ui_fzf_since 0.68 && newer+=( --preview-wrap-sign='   ' )
  local -a run=( fzf "${_ui_fzf_opts[@]}" --no-hscroll \
    --input-label="$(<$dir/label-$first)" \
    --list-label="$keys" \
    --preview-label="$pkeys" \
    --prompt="$first ❯ " \
    --query="${CF_QUERY-}" \
    --delimiter=$'\t' --with-nth=13 \
    --tiebreak=begin,index \
    --expect=ctrl-e,ctrl-y,ctrl-x \
    --bind="ctrl-s:transform:$cycle" \
    --bind="ctrl-r:transform:$hist" \
    "${jumps[@]}" "${maps[@]}" \
    --bind="ctrl-o:execute:$CF_OPEN" \
    --preview="$CF_PREVIEW" \
    --preview-window='right,45%,wrap,<100(down,45%,wrap)' \
    "${newer[@]}" )
  if [[ -z ${maps[(r)--print-query]-} ]]; then
    $run
    return
  fi
  local out rc
  out=$($run); rc=$?
  (( rc > 1 )) && return rc
  cf::map_answer $dir "$out"
}
