# Interactive shell setup for the WSI curation image.
# Sourced from /etc/bash.bashrc.

[[ $- == *i* ]] || return

shopt -s histappend checkwinsize globstar
HISTCONTROL=ignoreboth
HISTSIZE=10000

alias ls='ls --color=auto'
alias ll='ls -lAh --color=auto'
alias grep='grep --color=auto'

# --- prompt -----------------------------------------------------------------
#
#   ╭─ 🔬 wsi  /work/slides  ✘ 2
#   ╰─❯
#
# \[ \] wrap the colour codes so readline measures the line correctly.

__wsi_reset='\[\e[0m\]'
__wsi_dim='\[\e[38;5;240m\]'
__wsi_magenta='\[\e[1;38;5;205m\]'
__wsi_cyan='\[\e[1;38;5;81m\]'
__wsi_green='\[\e[1;38;5;114m\]'
__wsi_red='\[\e[1;38;5;203m\]'

__wsi_status_segment() {
    local exit_code=$1
    if ((exit_code != 0)); then
        printf '%s' "  ${__wsi_red}✘ ${exit_code}${__wsi_reset}"
    fi
}

__wsi_arrow_colour() {
    local exit_code=$1
    if ((exit_code == 0)); then
        printf '%s' "${__wsi_green}"
    else
        printf '%s' "${__wsi_red}"
    fi
}

__wsi_build_prompt() {
    # Must be read first: anything else here would overwrite $?.
    local exit_code=$?
    local top="${__wsi_dim}╭─${__wsi_reset} 🔬 ${__wsi_magenta}wsi${__wsi_reset}"
    top+="  ${__wsi_cyan}\w${__wsi_reset}$(__wsi_status_segment "${exit_code}")"
    local bottom="${__wsi_dim}╰─${__wsi_reset}$(__wsi_arrow_colour "${exit_code}")❯${__wsi_reset} "
    PS1="\n${top}\n${bottom}"
}

PROMPT_COMMAND=__wsi_build_prompt

# --- banner -----------------------------------------------------------------

wsi-tools() {
    cat <<'EOF'

  🔬 WSI curation environment

    Bio-Formats      showinf, bfconvert, tiffcomment, xmlvalid, ...
    OpenSlide        slidetool, openslide-show-properties, ...
    libtiff          tiffinfo, tiffdump, tiffcp, tiffset, tiffsplit, ...
    exiftool         exiftool
    anonymize-slide  anonymize-slide   (modifies slides IN PLACE)
    coverslip        coverslip inspect | redact | scrub | verify
    rclone           rclone

  Run `wsi-tools` to see this list again.
EOF
}

# Only greet the outermost shell, not every nested bash.
if [[ -z ${WSI_BANNER_SHOWN:-} ]]; then
    export WSI_BANNER_SHOWN=1
    wsi-tools
fi
