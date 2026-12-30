# awk -v name=NAME -f readme_block.awk FILE: the zsh code blocks that each follow
# a `<!-- NAME -->`, in their order.
$0 == "<!-- " name " -->" { want = 1; next }
want && $0 == "```zsh" { inside = 1; want = 0; next }
inside && $0 == "```" { inside = 0 }
inside { print }
