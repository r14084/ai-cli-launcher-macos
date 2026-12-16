#!/bin/zsh
# Links the aiuse command-line tools into ~/.local/bin (or the folder given as $1):
#   aiuse, ai-usage-dashboard, aiuse-gui, claude-pick, codex-pick
# The links point into this folder, so `git pull` updates them. A file that already exists
# and isn't one of these links is left alone.
set -eu
here=${0:A:h}
bin=${1:-$HOME/.local/bin}
mkdir -p -- "$bin"

link() {
  local target=$here/$1 name=$bin/$2
  if [[ -L $name && ${name:A} == ${target:A} ]]; then
    print "ok       $name"
  elif [[ -e $name || -L $name ]]; then
    print -u2 "skipped  $name already exists. Move it away to use this copy."
  else
    ln -s -- "$target" "$name"
    print "linked   $name -> $target"
  fi
}

for tool in ai-usage-dashboard aiuse-gui claude-pick codex-pick; do
  link $tool $tool
done
link ai-usage-dashboard aiuse

if (( ! ${path[(Ie)${bin:A}]} && ! ${path[(Ie)$bin]} )); then
  print -u2 "note     $bin is not on your PATH. Add it in ~/.zshrc: path=(\"$bin\" \$path)"
fi
