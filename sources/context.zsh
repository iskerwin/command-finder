# Structured entries in file feeds. Only use literal tokens, never expand the editing buffer.
# Return 1 to use the normal picker. A handled context (including cancel) returns 0.
# @internal
cf::context() {
  emulate -L zsh
  setopt extendedglob
  local mode=${1-pick} input=$LBUFFER
  [[ -n $input && $+commands[jq] == 1 ]] || return 1
  local -a files parts=( ${(z)input} )
  local src
  for src in "$CF_SOURCES[@]"; do [[ -f $src ]] && files+=( "$src" ); done
  (( $#files && $#parts )) || return 1
  local first=$parts[1] typed='' base='' prefix='' id parent label help flags keywords usage
  local -A parents descriptions helps options terms names scores
  local -a ids choices fields
  # ASCII command/flag identifiers, arbitrary Unicode in descriptions, help and positional values.
  while IFS=$CF_SEP read -r id parent label help flags keywords usage; do
    [[ -n $id ]] || continue
    ids+=( "$id" )
    parents[$id]=$parent descriptions[$id]=$label helps[$id]=$help options[$id]=$flags
    terms[$id]=$keywords names[$id]=$usage
  done < <(jq -Rr --arg sep "$CF_SEP" --arg first "$first" '
    def flat: tostring | gsub("[[:cntrl:]]"; " ");
    fromjson? | select(type=="object" and (.path | type)=="string") |
    select((.path|split(" ")[0])==$first or (.path|startswith($first) and ($first|endswith("-")))) |
    select(.path|test("^[a-zA-Z0-9_.-]+( [a-zA-Z0-9_.-]+)*$")) |
    [.path, (.parent//""), (.desc|flat), ((.help//[])|map(flat)|join("\u001e")),
     ([(.options//[])[]|select(.flag|test("^--?[a-zA-Z0-9_-]+$"))|
       [.flag, (.value|flat), (.desc|flat), (.preset//""|flat)]|join("\u001d")]|join("\u001c")),
     ((.keywords//[])|join(" ")|flat), (.name|flat)] | join($sep)' -- $files)
  (( $#ids )) || return 1

  local -i count=0
  local word candidate
  for word in "$parts[@]"; do
    candidate=${base:+$base }$word
    (( ${+parents[$candidate]} )) || break
    base=$candidate
    (( ++count ))
  done
  if [[ $mode == help ]]; then
    [[ -n $base ]] || return 1
    print -rl -- "${(@ps:\x1e:)helps[$base]}"
    return 0
  fi

  local readonly_mode=0
  local unsafe='[;&|<>()$`\\]'
  [[ -n $RBUFFER || $input == *$'\n'* || $input =~ $unsafe ]] && readonly_mode=1
  for word in "$parts[@]"; do
    [[ $word == [\'\"]* && ${word[-1]} != ${word[1]} ]] && readonly_mode=1
  done
  local score rest
  while IFS=$CF_SEP read -r id score rest; do
    scores[$id]=$score
  done < <(cf::history_scores)
  for id in "$ids[@]"; do
    [[ ${parents[$id]} == "$base" ]] || continue
    choices+=( "${scores[${names[$id]}]:-0}"$'\t'"$id"$'\t'"${descriptions[$id]}"$'\t'"${helps[$id]}"$'\t'"${terms[$id]}" )
  done
  local flag value desc spec preset
  if (( $#choices )); then
    if (( $#parts > count )); then
      typed=$parts[-1]
      (( $#parts == count + 1 )) && [[ $input != *' ' ]] || readonly_mode=1
    fi
    prefix=${input%%[^ ]*}
    [[ -z $base ]] && typed=''
  else
    prefix=$input
    if [[ $input != *' ' && $parts[-1] == -* && $parts[-1] != *=* ]]; then
      typed=$parts[-1]
      prefix=${input%"$typed"}
    fi
    [[ $prefix == *' ' ]] || prefix+=' '
    for spec in "${(@ps:\x1c:)options[$base]}"; do
      [[ -n $spec ]] || continue
      fields=( "${(@ps:\x1d:)spec}" )
      flag=$fields[1] value=$fields[2] desc=$fields[3] preset=$fields[4]
      [[ -z $preset || $preset == [[:alnum:]]## ]] || continue
      if [[ -n $value && ${prefix% } == *" $flag" ]]; then
        readonly_mode=1
      fi
      [[ " $prefix " == *" $flag "* || " $prefix " == *" $flag="* ]] && continue
      [[ -n $preset ]] && flag+=" $preset"
      choices+=( "0"$'\t'"$flag"$'\t'"${value:+<$value> }$desc"$'\t'"${helps[$base]}"$'\t' )
    done
    if (( ! $#choices )); then
      readonly_mode=1
      choices+=( "0"$'\t'"$base"$'\t'"${descriptions[$base]}"$'\t'"${helps[$base]}"$'\t' )
    fi
  fi
  local picked title=${base:-$first}
  (( readonly_mode )) && title+=' · Read only'
  picked=$(print -rl -- "$choices[@]" | LC_ALL=C sort -s -t $'\t' -k1,1nr |
    cf::context_pick "$title" "$typed") || return 0
  [[ -n $picked ]] || return 0
  fields=( "${(@ps:\t:)picked}" )
  id=$fields[2]
  (( readonly_mode )) && return 0
  [[ -n $id ]] || return 0
  LBUFFER="$prefix$id "
  [[ $id == -* ]] || cf::history_add "${names[$id]}"
  return 0
}

cf::context_pick() {
  fzf "${_ui_fzf_opts[@]}" --prompt="$1 ❯ " --query="$2" --delimiter=$'\t' --with-nth=2,3,5 \
    --no-multi --bind='ctrl-x:ignore' --tiebreak=begin,index \
    --preview='printf "%s\n" {4} | tr "\036" "\n"' --preview-window='right,50%,wrap,<100(down,50%,wrap)'
}

cf::help() {
  local content
  if content=$(cf::context help); then
    zle -M "$content"
  elif (( ${+widgets[cf::previous_help]} )); then
    zle cf::previous_help
  fi
}
