#!/usr/bin/env bash
# Connect an AI assistant to the PulsHealth server on this computer.
#
#   scripts/connect-ai.sh                        check, then show every client
#   scripts/connect-ai.sh claude-code|codex|vscode    check, then add it there
#   scripts/connect-ai.sh --ssh <user@server>    for an assistant on another
#                                                computer that can SSH here
#
# The running stack already holds a complete MCP server: the `mcp` container
# has the program and the product API's token. An assistant on this computer
# starts it with `docker exec -i <container> /mcp`, so there is nothing to
# compile, no token to copy into a client's settings, and no port to open.
# Over SSH the same command runs on the server.
#
# It first runs `/mcp check` in the container, which says in plain words what
# is wrong when a question could not be answered. It never changes server/.env
# or the stack, and prints no secret. Assistants that run in their provider's
# cloud (claude.ai, ChatGPT) cannot start a program here: docs/ai.md.
#
# Portable bash (3.2, macOS's default); needs docker with the compose plugin.

set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)

usage() { sed -n '2,/^$/s/^# \{0,1\}//p' "${BASH_SOURCE[0]}"; }
note() { printf '%s\n' "$*"; }
die() {
  printf 'connect-ai: %s\n' "$*" >&2
  exit 1
}

client=''
ssh_target=''
while [[ $# -gt 0 ]]; do
  case $1 in
    claude-code|codex|vscode)
      [[ -z $client ]] || die "name one client at a time"
      client=$1 ;;
    --ssh)
      [[ $# -ge 2 && -n $2 ]] || die "--ssh needs user@server, as you would type it after ssh"
      ssh_target=$2
      shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown argument '$1' (--help lists them)" ;;
  esac
  shift
done
# It goes into commands and JSON as is, and must not read as an ssh option.
[[ -z $ssh_target || $ssh_target =~ ^[A-Za-z0-9_][A-Za-z0-9_.@:-]*$ ]] \
  || die "'$ssh_target' is not a plain user@server or SSH host name"
[[ -z $ssh_target || -z $client ]] \
  || die "with --ssh the assistant is on another computer: run it without a client and paste what it prints there"

docker=$(command -v docker) || die "docker is not installed here. Run this on the computer that runs your PulsHealth server."

container=$("$docker" compose --project-directory "$root/server" -f "$root/server/docker-compose.yml" ps -q mcp 2>/dev/null | head -n 1) || true
[[ -n $container ]] || die "the mcp service is not running. Start the stack with \`make up\` (or \`make bootstrap\` the first time)."
# The name survives an update of the image; the id does not.
name=$("$docker" inspect --format '{{.Name}}' "$container")
name=${name#/}

note "Checking the server"
if report=$("$docker" exec "$name" /mcp check 2>/dev/null </dev/null); then
  if [[ -n $report ]]; then
    note "$report"
  else
    note "(this image is older than the check; continuing without it)"
  fi
else
  note "$report"
  die "an assistant would get no answers yet. Correct the line marked FAIL, then run this again."
fi

run=("$docker" exec -i "$name" /mcp)
[[ -z $ssh_target ]] || run=(ssh -T "$ssh_target" "${run[@]}")

# Every word is a path, a container name or a checked host name, so quoting
# for JSON is only adding the quotes; a docker path with a space still needs
# them in the shell form.
shell_command=''
json_args=''
for word in "${run[@]}"; do
  shell_command+=" $(printf '%q' "$word")"
done
for word in "${run[@]:1}"; do
  json_args+="${json_args:+, }\"$word\""
done

if [[ -n $client ]]; then
  case $client in
    claude-code) add=(claude mcp add --scope user pulshealth -- "${run[@]}") ;;
    codex) add=(codex mcp add pulshealth -- "${run[@]}") ;;
    vscode) add=(code --add-mcp "{\"name\": \"pulshealth\", \"command\": \"${run[0]}\", \"args\": [$json_args]}") ;;
  esac
  command -v "${add[0]}" >/dev/null 2>&1 \
    || die "the '${add[0]}' command is not on this computer. Run this without a client to see what to paste."
  note ""
  "${add[@]}" || die "${add[0]} refused (above). If pulshealth is already connected there, remove it first."
  note ""
  note "Connected. Start a new conversation and ask: What health data do you have about me?"
  exit 0
fi

where="this computer"
[[ -z $ssh_target ]] || where="the other computer (SSH there must work without asking for a password)"
cat <<EOF

Paste one of these on $where. Nothing here is secret.

Claude Code
  claude mcp add --scope user pulshealth --$shell_command

Codex
  codex mcp add pulshealth --$shell_command

VS Code
  code --add-mcp '{"name": "pulshealth", "command": "${run[0]}", "args": [$json_args]}'

Claude Desktop (Settings, Developer, Edit Config) and Cursor (~/.cursor/mcp.json)
  {
    "mcpServers": {
      "pulshealth": {
        "command": "${run[0]}",
        "args": [$json_args]
      }
    }
  }

Then start a new conversation and ask: What health data do you have about me?
Assistants on the web or a phone, such as claude.ai and ChatGPT: docs/ai.md
EOF
