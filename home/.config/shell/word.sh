# word_at: S and E become the ends of the word at column CX of line L; false on a
# space or past the text. Builtins only (tmux-copy-expand, tmux-copy-open-link).
word_at() {
    [[ $CX -lt ${#L} && ${L:CX:1} != " " ]] || return 1
    S=$CX E=$CX
    while (( S > 0 )) && [[ ${L:S-1:1} != " " ]]; do ((S--)); done
    while (( E < ${#L} )) && [[ ${L:E:1} != " " ]]; do ((E++)); done
}
