# command-finder/sources/feed.zsh

# Entries that another program supplies, one JSON object a line (JSONL), from each CF_SOURCES entry:
# a file to read, or a command (split like shell words, not evaluated) whose output is read. Fields:
#   name      required: what is listed and inserted (up to a [ or < placeholder, as for catalog lines)
#   desc      the description column
#   view      the tab it goes in (like "# @kind:"); none: Commands
#   keywords  list of words that find it in the search but are not shown
#   help      preview lines under [usage]: a string (lines separated by \n) or a list of lines
#   source    <path>[:line] that Ctrl-O opens; a leading ~/ is your home
#   group     tag for cf::tag
#   effect    what it changes, "read" when nothing; with CF_RUN_READ_ONLY=1 only a "read" entry that needs nothing
#             more typed is run by Ctrl-X, the rest are inserted
#   status    command the preview runs under [now]; keep it fast
# A line with a type is not an entry but part of the map (sources/map.zsh). Lines that are not a JSON object with a name are skipped; unknown fields are ignored. Needs jq.
(( ${+CF_SOURCES} )) || typeset -ga CF_SOURCES=()

# Output: command \x1f name \x1f desc \x1f help \x1f file \x1f line \x1f view \x1f group \x1f status \x1f keywords
cf::source_feed() {
  (( $#CF_SOURCES )) || return 0
  if (( ! $+commands[jq] )); then
    _ui_warn 'command-finder: CF_SOURCES needs jq (cf-doctor)'
    return 0
  fi
  { if [[ -n ${CF_FEED-} ]]; then command cat -- $CF_FEED; else cf::feed_raw; fi } | jq -Rr --arg sep $CF_SEP '
    def flat: tostring | gsub("\t"; "    ") | gsub("[\u0000-\u001f]"; " ");
    def lines: if type == "array" then map(tostring) | join("\n") else tostring end;
    fromjson? | select(type == "object" and (.type // "") == "" and (.name | type) == "string" and (.name | test("\\S"))) |
    ((.source // "") | tostring | sub("^~/"; env.HOME + "/")) as $src |
    ((try ($src | capture("^(?<f>.*):(?<l>[0-9]+)$")) catch null) // {f: $src, l: (if $src == "" then "" else "1" end)}) as $at |
    ["command", (.name | flat), (.desc // "" | flat),
     ((.help // "") | lines | split("\n") | map(flat) | join("\u001e")),
     ($at.f | flat), $at.l, (.view // "" | flat | gsub("[/ ]"; "-")), (.group // "" | flat), (.status // "" | flat),
     ((.keywords // []) | if type == "array" then map(tostring) | join(" ") else tostring end | flat)]
    | join($sep)'
}
