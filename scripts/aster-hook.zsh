# Aster shell integration (zsh).
#
# Add to ~/.zshrc:
#     source /path/to/aster/scripts/aster-hook.zsh
#
# What it does: when a command that *looks like* running tests, building, or
# committing finishes, it tells Aster whether it succeeded — so Aster can
# celebrate green tests and facepalm at red ones.
#
# Privacy: only the category ("tests"/"build"/"commit"), the tool name and
# pass/fail are sent, locally, via the aster:// URL scheme. Never the command
# text, its output or your files. Nothing is sent if Aster isn't running.
#
# Bonus command:  aster say "hello"   ·   aster celebrate   ·   aster remind 25 "stretch"

typeset -g __aster_kind="" __aster_tool=""

__aster_send() {
  pgrep -xq Aster || return 0
  ( open -g "aster://$1" >/dev/null 2>&1 & )
}

__aster_urlencode() {
  local LC_ALL=C str="$1" out="" c i
  for (( i = 1; i <= ${#str}; i++ )); do
    c="${str[i]}"
    case "$c" in
      [a-zA-Z0-9.~_-]) out+="$c" ;;
      *) out+=$(printf '%%%02X' "'$c") ;;
    esac
  done
  print -rn -- "$out"
}

__aster_preexec() {
  local cmd="${1## }"
  __aster_kind="" __aster_tool=""
  case "$cmd" in
    (flutter\ test*|fvm\ flutter\ test*)        __aster_kind=tests __aster_tool=flutter ;;
    (dart\ test*)                              __aster_kind=tests __aster_tool=dart ;;
    (swift\ test*)                             __aster_kind=tests __aster_tool=swift ;;
    (xcodebuild*\ test*)                       __aster_kind=tests __aster_tool=xcodebuild ;;
    (npm\ test*|npm\ run\ test*|yarn\ test*|pnpm\ test*|pnpm\ run\ test*|bun\ test*|npx\ jest*|npx\ vitest*|jest*|vitest*)
                                               __aster_kind=tests __aster_tool=js ;;
    (pytest*|python*\ -m\ pytest*)             __aster_kind=tests __aster_tool=pytest ;;
    (./gradlew*\ test*|gradle*\ test*|./gradlew*Test*)
                                               __aster_kind=tests __aster_tool=gradle ;;
    (cargo\ test*)                             __aster_kind=tests __aster_tool=cargo ;;
    (go\ test*)                                __aster_kind=tests __aster_tool=go ;;
    (git\ commit*)                             __aster_kind=commit ;;
    (flutter\ build*|swift\ build*|xcodebuild*|./gradlew\ assemble*|./gradlew\ build*|npm\ run\ build*|cargo\ build*|make|make\ *)
                                               __aster_kind=build ;;
  esac
  [[ $__aster_kind == tests ]] && __aster_send "event/tests?status=start&tool=$__aster_tool"
  return 0
}

__aster_precmd() {
  local code=$?
  [[ -z $__aster_kind ]] && return 0
  local result=fail
  (( code == 0 )) && result=pass
  case $__aster_kind in
    tests)  __aster_send "event/tests?status=$result&tool=$__aster_tool" ;;
    build)  __aster_send "event/build?status=$result" ;;
    commit) (( code == 0 )) && __aster_send "event/commit" ;;
  esac
  __aster_kind=""
  return 0
}

aster() {
  case "$1" in
    say)       shift; __aster_send "say?text=$(__aster_urlencode "$*")" ;;
    next)      __aster_send "next" ;;
    remind)    shift; __aster_send "remind?in=${1:-25}&text=$(__aster_urlencode "${*:2}")" ;;
    celebrate) __aster_send "celebrate" ;;
    face)      __aster_send "face/$2" ;;
    do)        __aster_send "do/$2" ;;
    stage)     __aster_send "stage" ;;
    done)      shift; __aster_send "event/task?name=$(__aster_urlencode "$*")" ;;
    *) print "usage: aster say <text> | next | remind <min> [text] | celebrate | face <name> | do <trick> | stage | done <task>" ;;
  esac
}

autoload -Uz add-zsh-hook
add-zsh-hook preexec __aster_preexec
add-zsh-hook precmd __aster_precmd
