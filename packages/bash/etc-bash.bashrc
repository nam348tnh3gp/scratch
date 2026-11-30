# shellcheck shell=bash

# Command history tweaks:
# - Append history instead of overwriting
#   when shell exits.
# - When using history substitution, do not
#   exec command immediately.
# - Do not save to history commands starting
#   with space.
# - Do not save duplicated commands.
shopt -s histappend
shopt -s histverify
export HISTCONTROL=ignoreboth

# Default command line prompt.
PROMPT_DIRTRIM=2
# Test if PS1 is set to the upstream default value, and if so overwrite it with our default.
# This allows users to override $PS1 by passing it to the invocation of bash as an environment variable
[[ "$PS1" == '\s-\v\$ ' ]] && PS1='\[\e[0;32m\]\w\[\e[0m\] \[\e[0;97m\]\$\[\e[0m\] '

if [[ -r "@SCRATCH_PREFIX@/share/bash-completion/bash_completion" ]]; then
	# shellcheck source=@SCRATCH_PREFIX@/share/bash-completion/bash_completion
	. "@SCRATCH_PREFIX@/share/bash-completion/bash_completion"
fi
# vim: set noet ft=bash tw=4 sw=4 ff=unix
