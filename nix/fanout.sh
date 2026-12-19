# fanout: the same branch as a git worktree in several repos, each with an
# optional agent, for work that spans repos. Packaged as `fanout`
# (writeShellApplication adds the shebang and strict mode); hc and herdr-app
# come from PATH.
#
#   fanout [options] <branch> [target...]
#   fanout --remove [options] <branch> [target...]
#
# A target is a repo folder (absolute, ~/..., or relative to ~/Code), or
# <machine>:<folder> for a machine from `hc machine ls`. --project adds the
# targets listed in ~/.config/fanout/projects/<name>, one per line.
#
# Checkouts go beside each repo, as the patched Herdr worktree dialog puts
# them: <repo's parent>/<repo>.worktrees/<branch, slashes as dashes>. git's
# post-checkout hook (~/.config/git/hooks) carries direnv approval over to an
# identical .envrc.

usage() {
    cat <<'EOF'
usage: fanout [options] <branch> [target...]

  -p, --project NAME  add the targets in ~/.config/fanout/projects/NAME
  -a, --agent CMD     start CMD (a program with its arguments, or an hc
                      template) in each worktree
  -t, --task TEXT     the agent's first message (a template's task)
  -s, --space         give each a Herdr space of its own, kept after this
                      terminal ends (default: a helper of this terminal)
  -b, --base REF      start a new branch from REF (default: the target's HEAD)
      --remove        remove the worktrees instead (the branches stay)
  -n, --dry-run       print what would happen
  -h, --help

A target is a repo folder (absolute, ~/..., or under ~/Code) or
<machine>:<folder>, the machine as `hc machine ls` names it.
EOF
}

die() { echo "fanout: $*" >&2; exit 2; }

project_dir="${XDG_CONFIG_HOME:-$HOME/.config}/fanout/projects"
agent="" task="" space=0 base="" remove=0 dry=0
targets=()

while (($#)); do
    case "$1" in
        -p | --project)
            [[ -n "${2:-}" ]] || die "$1 needs a name"
            [[ -f "${project_dir}/$2" ]] || die "no project $2 in ${project_dir}"
            while IFS= read -r line; do
                line="${line%%#*}"
                line="${line#"${line%%[![:space:]]*}"}"
                line="${line%"${line##*[![:space:]]}"}"
                [[ -n "${line}" ]] && targets+=("${line}")
            done <"${project_dir}/$2"
            shift 2
            ;;
        -a | --agent) agent="${2:?$1 needs a command}"; shift 2 ;;
        -t | --task) task="${2:?$1 needs text}"; shift 2 ;;
        -s | --space) space=1; shift ;;
        -b | --base) base="${2:?$1 needs a ref}"; shift 2 ;;
        --remove) remove=1; shift ;;
        -n | --dry-run) dry=1; shift ;;
        -h | --help) usage; exit 0 ;;
        --) shift; break ;;
        -*) die "unknown option $1 (see --help)" ;;
        *) break ;;
    esac
done

branch="${1:-}"
[[ -n "${branch}" ]] || { usage >&2; exit 2; }
shift
targets+=("$@")
((${#targets[@]})) || die "no targets: name some, or use --project"
git check-ref-format --branch "${branch}" >/dev/null 2>&1 || die "not a valid branch name: ${branch}"
slug="${branch//\//-}"

# Run a shell script here, or on a machine through hc (its args passed as is).
on_sh() {
    local machine="$1"
    shift
    if [[ -z "${machine}" ]]; then
        sh -c "$@"
    else
        hc exec --on "${machine}" sh -c "$@"
    fi
}

# Resolve a folder on its machine: ~ and relative paths, and the main
# checkout's path, name and the checkout path for the branch.
# Prints: main<TAB>name<TAB>worktree<TAB>top (the folder's own checkout)
# shellcheck disable=SC2016 # expanded by the remote sh
resolve='
set -e
d="$1"
case "$d" in "~") d="$HOME" ;; "~/"*) d="$HOME/${d#"~/"}" ;; /*) ;; *) d="$HOME/Code/$d" ;; esac
[ -d "$d" ] || { echo "no folder $d" >&2; exit 1; }
common=$(git -C "$d" rev-parse --path-format=absolute --git-common-dir)
main=${common%/.git}
name=${main##*/}
[ "$name" = .bare ] && { main=${main%/.bare}; name=${main##*/}; }
printf "%s\t%s\t%s\t%s\n" "$main" "$name" "${main%/*}/$name.worktrees/$2" "$(git -C "$d" rev-parse --show-toplevel)"
'

# shellcheck disable=SC2016
add='
set -e
main=$1 wt=$2 branch=$3 base=$4 from=$5
if git -C "$main" worktree list --porcelain | grep -qxF "worktree $wt"; then
    echo "exists"; exit 0
fi
mkdir -p "${wt%/*}"
if git -C "$main" show-ref --verify --quiet "refs/heads/$branch"; then
    git -C "$main" worktree add "$wt" "$branch" >&2
else
    git -C "$from" worktree add -b "$branch" "$wt" "${base:-HEAD}" >&2
fi
echo "added"
'

# shellcheck disable=SC2016
rm_wt='
set -e
main=$1 wt=$2
git -C "$main" worktree list --porcelain | grep -qxF "worktree $wt" || { echo "absent"; exit 0; }
git -C "$main" worktree remove "$wt" >&2
echo "removed"
'

hex() { od -An -N16 -tx1 /dev/urandom | tr -d ' \n'; }

# hc names: 1-32 of a-z 0-9 - _
term_name() {
    local n
    n="$(tr '[:upper:]' '[:lower:]' <<<"$1" | tr -c 'a-z0-9_\n-' '-')"
    echo "${n:0:32}"
}

status=0
for target in "${targets[@]}"; do
    machine="" folder="${target}"
    if [[ "${target}" == *:* && "${target%%:*}" != */* ]]; then
        machine="${target%%:*}" folder="${target#*:}"
    fi
    where="${machine:+${machine}:}${folder}"

    if ! info="$(on_sh "${machine}" "${resolve}" sh "${folder}" "${slug}")"; then
        echo "fanout: ${where}: not a git repo" >&2
        status=1
        continue
    fi
    IFS=$'\t' read -r main name wt top <<<"${info}"

    if ((remove)); then
        if ((dry)); then echo "would remove ${where}: ${wt}"; continue; fi
        result="$(on_sh "${machine}" "${rm_wt}" sh "${main}" "${wt}")" || { status=1; continue; }
        echo "${result} ${machine:+${machine}:}${wt}"
        continue
    fi

    if ((dry)); then
        echo "would add ${where}: ${wt} (${branch})${agent:+, start ${agent}}"
        continue
    fi
    if ! result="$(on_sh "${machine}" "${add}" sh "${main}" "${wt}" "${branch}" "${base}" "${top}")"; then
        echo "fanout: ${where}: git worktree add failed" >&2
        status=1
        continue
    fi
    echo "${result} ${machine:+${machine}:}${wt}"

    if [[ -n "${agent}" ]] || ((space)); then
        run=(hc run --bg --cwd "${wt}")
        [[ -n "${machine}" ]] && run+=(--on "${machine}")
        # Labels for an id Herdr doesn't know yet make a new space and tab.
        ((space)) && run+=(--keep --outlive-parent --label "herdr.space=sp$(hex)" --label "herdr.tab=tb$(hex)")
        cmd=()
        [[ -n "${agent}" ]] && read -r -a cmd <<<"${agent}"
        [[ -n "${task}" ]] && cmd+=("${task}")
        ((${#cmd[@]})) && cmd=(-- "${cmd[@]}")

        # Names are unique among a machine's live terminals: repos with the
        # same name (or a rerun) fall back to the owner folder, then a number.
        owner="${main%/*}"
        owner="${owner##*/}"
        started=""
        for tname in "${name}-${slug}" "${owner}-${name}-${slug}" "${name}-${slug}"-{2..9}; do
            tname="$(term_name "${tname}")"
            if out="$("${run[@]}" --name "${tname}" "${cmd[@]}" 2>&1)"; then
                started="${tname}"
                break
            fi
            [[ "${out}" == *name_taken* ]] || break
        done
        if [[ -n "${started}" ]]; then
            echo "  started ${machine:+${machine}/}${started}${agent:+ (${agent})}"
        else
            echo "fanout: ${where}: hc run failed: ${out}" >&2
            status=1
        fi
    fi
done
exit "${status}"
