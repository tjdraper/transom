#!/usr/bin/env fish
# A sample of fish, for the tests.
set -g MAX_ORDERS 50
set -gx REPORT_DIR "$HOME/.local/share/reports"
set --local shapes circle 'square' triangle
set -l prices 12 9 4.50
set -e unused
set -gx PATH ~/bin $PATH
alias ll="ls -l"
abbr --add gs 'git status'

function load_orders --description "Read the orders" --argument-names file limit
    set -l count 0
    while read --line row
        set -l fields (string split , -- $row)
        if test -z "$fields[1]"
            continue
        else if test $count -ge $limit -o -n "$fields[3..-1]"
            break
        else
            set count (math "$count + 1")
        end
    end <$file
    echo "loaded $count of $argv[1] from {$file}\n" \t 'it\'s done' "\$HOME is $HOME"
    return 0
end

function fish_prompt --on-variable PWD
    set -l last_status $status
    printf '%s%s%s> ' (set_color blue) (prompt_pwd) (set_color normal)
end

for shape in $shapes[1..2] *.order {a,b}.txt **
    switch $shape
        case circle 'oval*'
            echo round
        case '*.order'
            cat $shape | grep -c open >>count.log 2>&1
        case '*'
            echo (count $shapes) $(date +%s) "now $(date)" &| less
    end
end

if not command -q sqlite3; and status is-interactive
    echo "sqlite3 isn't installed" >&2
    exit 1
else if [ -d $REPORT_DIR ] || ! test -w /tmp
    mkdir -p $REPORT_DIR && cd $REPORT_DIR
end

begin
    set -lx LANG C
    sort orders.txt; or echo failed
end >sorted.txt 2>/dev/null

LANG=C DEBUG= sort -r names.txt &
functions -q load_orders; and load_orders orders.csv $MAX_ORDERS
echo $$name[1] ~/reports -$i
