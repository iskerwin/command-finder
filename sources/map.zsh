# command-finder/sources/map.zsh
# The map of tools: with it the picker opens on one line per tool, by domain, and Tab goes into a tool's commands.
# A CF_SOURCES feed supplies it, next to its entries (without these lines the picker has only the lists by type):
#   {"type": "tool", "domain": "Work", "name": "bills", "title": "Expenses", "desc": "sort, pack", "insert": "bills ",
#    "members": ["bills sort", "bills pack"], "help": [...], "keywords": [...], "source": "~/x:1"}
#       covers: entries it also owns that are only searched, not listed (a subcommand's own subcommands); reads: names
#       that change nothing (see CF_RUN_READ_ONLY)
#       members: names of entries, functions or aliases, in the order Tab lists them; insert: what Enter puts on the
#       command line (none: Enter goes into the tool, as Tab does)
#   {"type": "keywords", "name": "net-ip", "keywords": ["address"]}   more words that find a function or alias
#   {"type": "map", "home": "All tools", "other": "Shortcuts", "words": ["expenses"], "synonyms": [["sort", "tidy"]], "stop": ["how to"]}
#       home, other: the tab with every tool, and the one with the entries no tool has; words, synonyms and stop:
#       how text in a language without spaces is split (see cf::query_script)
#       "intent": {"only": ["只"], "without": ["不"], "look": ["看"], "find": ["找"], "finder": "tidy find"}: words that
#       say what is wanted of the others. only and without are read with the word after them (「只打包」, 「不打包」, as a
#       description would say it, with the first word of the list); look and find put commands known to change something
#       lower, and find puts the finder, a command that finds anything, first

# Every line the sources give, read once per picker (the program of a command source runs once)
cf::feed_raw() {
  local s
  for s in $CF_SOURCES; do
    if [[ -f $s ]]; then
      command cat -- $s
    else
      ${(z)s} 2>/dev/null
    fi
  done
}

# Read the feed lines in $1/feed. Write $1/map-tools (domain, name, title, desc, help, insert, keywords, file, line),
# $1/map-members (tool, member, - when only searched), $1/map-more (name, keywords), $1/map-names (home, other),
# $1/words (one a line, synonyms tab-separated, stop words after "-", intents after "+"), $1/nodes (c parent name | o path flag value desc preset | e insert effect). Fails when there is no map.
cf::map_read() {
  local dir=$1
  jq -Rr '
    def flat: tostring | gsub("[\u0000-\u001f]"; " ");
    def lines: if type == "array" then map(tostring) | join("\n") else tostring end;
    fromjson? | select(type == "object") |
    if .type == "tool" and (.name | type) == "string" and (.domain | type) == "string" then
      (.domain | flat | gsub("[/ ]"; "-")) as $domain |
      ((.source // "") | tostring | sub("^~/"; env.HOME + "/")) as $src |
      ((try ($src | capture("^(?<f>.*):(?<l>[0-9]+)$")) catch null) // {f: $src, l: (if $src == "" then "" else "1" end)}) as $at |
      (["tool", $domain, (.name | flat | gsub("[/ ]"; "-")), (.title // "" | flat), (.desc // "" | flat),
        ((.help // "") | lines | split("\n") | map(flat) | join("\u001e")), (.insert // "" | flat),
        ((.keywords // []) | map(tostring) | join(" ") | flat), ($at.f | flat), $at.l] | join("\t")),
      ((.name | flat | gsub("[/ ]"; "-")) as $tool | (((.members // [])[] | ["member", $tool, flat, ""] | join("\t")), ((.covers // [])[] | ["member", $tool, flat, "-"] | join("\t")))),
      ((.reads // [])[] | ["node", "e", flat, "read"] | join("\t"))
    elif .type == "keywords" and (.name | type) == "string" then
      ["more", (.name | flat), ((.keywords // []) | map(tostring) | join(" ") | flat)] | join("\t")
    elif .type == "map" then
      (["names", (.home // "Tools" | flat | gsub("[/ ]"; "-")), (.other // "Other" | flat | gsub("[/ ]"; "-"))] | join("\t")),
      ((.words // [])[] | "word\t" + flat),
      ((.synonyms // [])[] | "word\t" + (map(flat) | join("\t"))),
      ((.stop // [])[] | "word\t-\t" + flat),
      ((.intent // {}) | to_entries[] | .key as $kind | .value | (if type == "array" then .[] else . end) | "word\t+\t\($kind)\t" + flat)
    elif (.name | type) == "string" then
      (if (.under // "") != "" then ["node", "c", .under, (.name | flat)] | join("\t") else empty end),
      (if (.path | type) == "string" then
        (if (.parent // "") != "" then ["node", "c", .parent, (.name | flat)] | join("\t") else empty end),
        (.path as $path | (.options // [])[] | select(.flag | test("^--[a-zA-Z0-9_-]+$")) |
          ["node", "o", $path, .flag, (.value // "" | flat), (.desc // "" | flat), (.preset // "" | flat)] | join("\t"))
      else empty end),
      (if (.effect // "") != "" then ["node", "e", (.path // .name | flat), (.effect | flat)] | join("\t") else empty end)
    else empty end' $dir/feed | $CF_AWK -F '\t' -v d="$dir" '
      { f = $1 == "tool" ? "map-tools" : $1 == "member" ? "map-members" : $1 == "names" ? "map-names" : $1 == "more" ? "map-more" : $1 == "word" ? "words" : "nodes"
        sub(/^[^\t]*\t/, ""); print > (d "/" f) }'
  [[ -s $dir/map-tools ]] || return 1
  [[ -s $dir/map-names ]] || print -r -- $'Tools\tOther' > $dir/map-names
  : >> $dir/map-members >> $dir/map-more >> $dir/words >> $dir/nodes
}

# Lists for the map, from the rendered view-All: view-<home>, view-<domain> (one line per tool), "view-<domain> › <tool>"
# (its members), view-<other>; find-<home> and find-<domain> also hold the commands, for when something is typed;
# up-<view>: where going back leads. reply: the views with a tab.
cf::map_views() {
  local dir=$1 home other d r id name title
  IFS=$'\t' read -r home other < $dir/map-names
  local -a f rows domains tools
  local -i wd=0 wn=0 wt=0
  rows=( "${(@f)$(<$dir/map-tools)}" )
  for r in $rows; do
    f=( "${(@ps:\t:)r}" )
    (( ${domains[(Ie)$f[1]]} )) || domains+=( $f[1] )
    (( ${(m)#f[1]} > wd )) && wd=${(m)#f[1]}
    (( ${(m)#f[2]} > wn )) && wn=${(m)#f[2]}
    (( ${(m)#f[3]} > wt )) && wt=${(m)#f[3]}
  done
  command rm -f -- $dir/view-$home
  local last line show far=${(l:200:)}   # keywords are searched, but pushed off the screen
  for d in $domains; do
    last=''
    for r in $rows; do
      f=( "${(@ps:\t:)r}" )
      [[ $f[1] == $d ]] || continue
      id="$d › $f[2]"   # the tool's own view, in the group field
      cf::fit "$f[2]" $wn; name=$REPLY
      cf::fit "$f[3]" $wt; title=$REPLY
      # the same fields as any entry: type name desc detail file line uses insert kind group status keywords
      line="tool"$'\t'"$f[2]"$'\t'"$f[4]"$'\t'"$f[5]"$'\t'"$f[8]"$'\t'"$f[9]"$'\t\t'"$f[6]"$'\t'"$f[3]"$'\t'"$id"$'\t\t'"$f[7]"
      show="$CF_C[green]$name$CF_C[reset]  $CF_C[fg]$title$CF_C[reset]  $CF_C[dim]$f[4]$CF_C[reset]"
      print -r -- "$line"$'\t'"$show${f[7]:+$far$CF_C[dim]$f[7]$CF_C[reset]}" >> $dir/view-$d
      # on the home tab the domain is written once, beside its first tool; typed text finds a tool by its domain too
      cf::fit "${${last:#$d}:-$d}" $wd
      [[ $last == $d ]] && cf::fit '' $wd
      print -r -- "$line"$'\t'"$CF_C[purple]$REPLY$CF_C[reset]  $show$far$CF_C[dim]$f[7] $d$CF_C[reset]" >> $dir/view-$home
      last=$d
      tools+=( "$f[2]"$'\t'"$id" )
      print -rn -- $d > "$dir/up-$id"
    done
    print -rn -- $home > $dir/up-$d
  done
  # Split the commands: each tool's, in the order of its members; a name defined twice shows the one listed last.
  # find-<view> is what typed text looks through: the tools, then their commands, then the rest
  $CF_AWK -F '\t' -v d="$dir" -v home="$home" '
    # a row with more keywords (field 12)
    function words(r, add,   f, k, i) {
      if (add == "") return r
      k = split(r, f, "\t"); f[12] = f[12] add; r = f[1]
      for (i = 2; i <= k; i++) r = r "\t" f[i]
      return r
    }
    function copy(from, to,   l) { while ((getline l < from) > 0) print l > to; close(from) }
    FILENAME ~ /map-tools$/ {
      tools++; name[tools] = $2; id[$2] = $1 " › " $2; about[$2] = $1 " " $2 " " $3 " " $4; in_domain[$2] = $1
      if (!($1 in seen)) { seen[$1] = 1; domain[++domains] = $1 }
      next
    }
    FILENAME ~ /map-more$/ { more[$1] = more[$1] " " $2; next }
    FILENAME ~ /map-members$/ { n++; tool[n] = $1; member[n] = $2; only[n] = $3; owned[$2] = 1; next }
    { if (!($2 in row)) order[++m] = $2; row[$2] = $0 }
    END {
      for (i = 1; i <= n; i++) if (member[i] in row) {
        line = words(row[member[i]], more[member[i]]) "\t" about[tool[i]]
        if (only[i] == "") print line > (d "/view-" id[tool[i]])
        all[tool[i]] = all[tool[i]] line "\n"
      }
      copy(d "/view-" home, d "/find-" home)
      for (i = 1; i <= domains; i++) copy(d "/view-" domain[i], d "/find-" domain[i])
      for (i = 1; i <= tools; i++) {
        printf "%s", all[name[i]] > (d "/find-" home)
        printf "%s", all[name[i]] > (d "/find-" in_domain[name[i]])
      }
      for (i = 1; i <= m; i++) if (!(order[i] in owned)) {
        print row[order[i]] > (d "/rest")
        print words(row[order[i]], more[order[i]]) > (d "/find-" home)
      }
    }' $dir/map-tools $dir/map-more $dir/map-members $dir/view-All
  command ln -f -- $dir/find-$home $dir/find-All   # the same answers from the lists as from the map
  for id in "${(@)tools#*$'\t'}"; do : >> "$dir/view-$id"; done
  reply=( $home $domains )
  if [[ -s $dir/rest ]]; then
    command mv -f -- $dir/rest $dir/view-$other
    print -rn -- $home > $dir/up-$other
    reply+=( $other )
  fi
}

# One list per command with subcommands or options, made when Tab opens it. $1 dir, $2 the command, $3 the view it is in
cf::drill() {
  emulate -L zsh
  local dir=$1 cmd=$2 from=$3 view="› ${2//\//-}" kind at flag value desc preset
  local -a out
  if [[ ! -s $dir/view-$view ]]; then
    $CF_AWK -F '\t' -v p="$cmd" '
      FILENAME ~ /nodes$/ { if ($1 == "c" && $2 == p) want[$3] = ++n; next }
      $2 in want { row[want[$2]] = $0 }
      END { for (i = 1; i <= n; i++) if (i in row) print row[i] }' $dir/nodes $dir/view-All > $dir/view-$view
    # then its options
    while IFS=$CF_SEP read -r kind at flag value desc preset; do
        [[ $kind == o && $at == "$cmd" ]] || continue
        out+=( "option"$'\t'"$flag${preset:+ $preset}"$'\t'"$desc"$'\t\t\t\t\t'"$cmd $flag${preset:+ $preset} "$'\t'"$cmd"$'\t\t\t'$'\t'"$CF_C[cyan]${(mr:24:)${:-$flag${preset:+ $preset}${value:+ <$value>}}}$CF_C[reset]  $desc" )
    done < <(tr '\t' "$CF_SEP" < $dir/nodes)
    (( $#out )) && print -rl -- $out >> $dir/view-$view
    [[ -s $dir/view-$view ]] || return 1
    print -rn -- $from > $dir/up-$view
    _ui_fzf_label grn " $CF_ICON[command]  ${from#› } › $cmd"
    print -rn -- $REPLY > $dir/label-$view
  fi
  REPLY=$view
}

# The script that answers what is typed: query.zsh <dir> <view> <text> writes the matching lines of the view, best
# first, to <dir>/found. fzf's own matching needs the letters in the order typed, so in a language without spaces 「发票打包」 would miss 「打包 … 发票」: such text is cut into the words the map
# knows (longest first), a synonym stands in for a word, and stop words and unknown leftovers go once a known word is
# found. A line has to hold every word; with fewer than three such lines, those that hold some of them follow. An
# ASCII word matches where a word starts (port is not in export), another not right after the word for "not". An intent (see the top) changes the order: what goes
# against it loses 4, what is described in those very words gains 4. When nothing matches, fzf's fuzzy search decides.
cf::query_script() {
  print -r -- "awk=${(qq)CF_AWK}"
  command cat <<'EOF'
emulate -R zsh
setopt extendedglob
local dir=$1 view=$2 text=${(L)3} line token word part rest list others
local -A known stop intent first
local -a words parts found left groups avoid only verbs
local -i n skipped look=0 find=0
local mark marked kind finder
print -rn -- "$view" > $dir/asked
list="$dir/find-$view"; [[ -f $list ]] || list="$dir/view-$view"
while IFS= read -r line; do
  parts=( "${(@ps:\t:)${(L)line}}" )
  if [[ $parts[1] == - ]]; then stop[$parts[2]]=1; continue; fi
  if [[ $parts[1] == + ]]; then
    if [[ $parts[2] == finder ]]; then finder=$parts[3]; continue; fi
    intent[$parts[3]]=$parts[2]
    : ${first[$parts[2]]:=$parts[3]}
    continue
  fi
  for word in $parts; do
    others=${(pj:\x1d:)${(@)parts:#$word}}   # the word typed goes first
    known[$word]=$word${others:+$'\x1d'$others}
  done
done < $dir/words
# plain ASCII and the rest, apart: 查ip is 查 and ip
for token in ${=text}; do
  while [[ -n $token ]]; do
    if [[ $token == [[:ascii:]]* ]]; then words+=( ${(M)token##[[:ascii:]]##} ); token=${token##[[:ascii:]]##}
    else words+=( ${(M)token##[^[:ascii:]]##} ); token=${token##[^[:ascii:]]##}; fi
  done
done
for token in $words; do
  if [[ $token == [[:ascii:]]* ]]; then groups+=( ${known[$token]:-$token} ); continue; fi
  found=() left=() rest=$token word="" mark="" marked="" skipped=0
  while [[ -n $rest ]]; do
    for (( n = $#rest > 12 ? 12 : $#rest; n > 0; n-- )); do
      (( ${+known[${rest[1,n]}]} || ${+stop[${rest[1,n]}]} || ${+intent[${rest[1,n]}]} )) && break
    done
    if (( n == 0 )); then word+=$marked$rest[1]; rest=${rest[2,-1]}; mark="" marked=""; continue; fi   # 别名: no intent after all
    part=${rest[1,n]} rest=${rest[n+1,-1]} kind=""
    (( ${+known[$part]} )) || kind=${intent[$part]-}
    [[ $kind == look && -n $word ]] && kind=""   # 检查, 调查: right after unknown text it is part of another word
    [[ -n $word ]] && { left+=( $word ); word="" }
    case $kind in
      only|without) mark=$kind marked=$part; continue ;;
      look) look=1; verbs+=( $part ); continue ;;
      find) find=1; verbs+=( $part ); continue ;;
    esac
    (( ${+known[$part]} )) || continue
    part=$known[$part] kind="$first[$mark]${part%%$'\x1d'*}"
    if [[ $mark == without ]]; then
      avoid+=( "$kind"$'\x1d'"$part" ); skipped=1
    else
      found+=( $part )
      [[ $mark == only ]] && only+=( $kind )
    fi
    mark="" marked=""
  done
  word+=$marked
  [[ -n $word ]] && left+=( $word )
  if (( $#found )); then groups+=( $found ); elif (( ! skipped )); then groups+=( $left ); fi
done
if (( ! $#groups && ! $#avoid )); then
  (( find )) && verbs+=( ${(ok)intent[(R)find]} )
  (( $#verbs )) && groups=( ${(pj:\x1d:)${(@u)verbs}} ) || groups=( ${=text} )
fi
# fields: 2 name, 3 desc, 4 help, 8 what it inserts, 9 view or title, 12 keywords, 14 the tool it belongs to. A tool's
# keywords are those of all its commands, so there they only find it: the command that has the word goes first
LC_ALL=C $awk -F '\t' -v q="${(pj:\x1e:)groups}" -v away="${(pj:\x1e:)avoid}" -v exact="${(pj:\x1e:)only}" -v neg="${first[without]-}" -v mild=$(( look || find )) -v finder="${${(M)find:#1}:+$finder}" '
  function has(w, t,   at, from, at0) {
    for (from = 1; (at = index(substr(t, from), w)) > 0; from += at) {
      at0 = from + at - 1
      if (w ~ /^[a-z]/ ? at0 < 2 || substr(t, at0 - 1, 1) !~ /[a-z]/ : at0 < 4 || !(substr(t, at0 - 3, 3) in without)) return 1
    }
    return 0
  }
  function one(g,   k, w, m, s) {
    m = split(g, w, "\035"); s = 0
    for (k = 1; k <= m; k++) {
      if (w[k] == name || index(" " keys " ", " " w[k] " ")) { s = 6; break }
      if (has(w[k], head)) s = 3
      else if (s < 1 && has(w[k], all)) s = 1
    }
    return s ? s + (has(w[1], head) > 0) : 0
  }
  function against(g,   k, w, m) {
    m = split(g, w, "\035")
    if (index(all, w[1])) return 4
    for (k = 2; k <= m; k++) if (has(w[k], all)) return -4
    return 0
  }
  BEGIN { n = split(q, group, "\036"); skip = split(away, no, "\036"); says = split(exact, phrase, "\036"); without[neg] = 1 }
  FILENAME ~ /nodes$/ { if ($1 == "e") effect[$2] = $3; next }
  {
    name = tolower($2); head = name " " tolower($3) ($1 == "tool" ? " " tolower($9) : ""); keys = $1 == "tool" ? "" : tolower($12)
    all = head " " tolower($12) " " tolower($4) " " tolower($9) " " tolower($14)
    sum = 0; hit = 0
    for (i = 1; i <= n; i++) if (p = one(group[i])) { sum += p; hit++ }
    run = $8 != "" ? $8 : $2; sub(/ +$/, "", run)
    if (finder != "" && run == finder && $1 != "tool") { hit = n; sum = 1000 }
    if (!hit) next
    for (i = 1; i <= says; i++) if (index(all, phrase[i])) sum += 4
    for (i = 1; i <= skip; i++) sum += against(no[i])
    if (mild && effect[run] != "" && effect[run] != "read") sum -= 4
    print (hit == n ? 1 : 2) "\t" sum "\t" NR "\t" $0
  }' $dir/nodes $list | LC_ALL=C sort -t $'\t' -k1,1n -k2,2nr -k3,3n |
  LC_ALL=C $awk -F '\t' '$1 == 1 || full < 3 { if ($1 == 1) full++; sub(/^[^\t]*\t[^\t]*\t[^\t]*\t/, ""); print }' > $dir/found
if [[ ! -s $dir/found ]]; then
  FZF_DEFAULT_OPTS= FZF_DEFAULT_OPTS_FILE= fzf --ansi -d $'\t' --with-nth=13 --filter="$3" < $list > $dir/found
fi
return 0
EOF
}
