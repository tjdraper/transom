#!/usr/bin/env zsh
# A sample of Zsh, for the tests.
emulate -L zsh
setopt extended_glob null_glob no_beep
unsetopt nomatch
autoload -Uz compinit add-zsh-hook && compinit
zmodload zsh/datetime
zstyle ':completion:*' matcher-list 'm:{a-z}={A-Z}'
bindkey '^R' history-incremental-search-backward

typeset -gU path fpath
typeset -A prices=(circle 12 square 9)
export REPORT_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/reports"
readonly MAX_ORDERS=50
integer count=0
float total=1.5e3
path=($HOME/bin $path)
alias ll='ls -l' 
alias -g G='| grep'

PROMPT='%F{blue}%~%f %(?.%#.%F{red}%#%f) '
RPROMPT="%B%n@%m%b"

function load_orders {
  local file=$1 line
  local -a lines=("${(@f)$(<$file)}")
  for line in $lines; do
    (( count++, total += ${line##*,} ))
  done
  print -r -- "first: $lines[1], last: $lines[-1], all: ${#lines}"
  print ${(j:, :)${(s:,:)line}} ${(U)line} ${(kv)prices}
}

report() {
  emulate -L zsh
  local -a files=( $REPORT_DIR/**/*.csv(.Nom[1,3]) )
  local name=${files[1]:t:r} dir=${files[1]:h}
  print -P "%F{green}${name}%f in $dir, ${+commands[git]}"
  print -l -- ${files:#*.bak} ${=name} ${~pattern} ${^path}
  print ${name//(#b)(o*)/$match[1]} ${name:u} ${name/#old/new}
}

() {
  local tmp=$(mktemp) status_line=$'done\n'
  print -rn -- $status_line >! $tmp
  diff =(sort a.txt) <(sort b.txt) >>| diff.log
  rm -f -- $tmp
}

for shape (circle square) print $shape $prices[$shape]
foreach file (*.order)
  print $file
end
repeat 3 print -n .
for i in {1..10..2}; { print $i }

if [[ -n $1 && $1 == <-> ]] {
  print "number: $1"
} elif (( $# == 0 )) {
  return 1
} else {
  print -u2 'usage: report [count]'
}

while (( count < MAX_ORDERS )) do
  (( count += 10 ))
done

case ${1:-run} in
  (start|run) load_orders orders.csv ;;
  stop) print stopping ;&
  st*) print status ;|
  *) print -- $argv $@ $? $pipestatus[1] ;;
esac

{
  print working
} always {
  unfunction load_orders
}

cat <<EOF
Total: $total for ${USER} on $(date +%F)
EOF
sqlite3 shop.db <<'SQL'
SELECT id FROM orders WHERE total > 100;
SQL
add-zsh-hook precmd report
