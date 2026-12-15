# GSD workspace — homelab + data-intensive book planning

gsd-pi v1.23.0 is installed **globally** on this Windows machine:
`C:\Users\Santiago\AppData\Roaming\npm\gsd.cmd` (package `@opengsd/gsd-pi`, Node v26.14.0).

## One missing piece: a model provider credential
There is no API key on this machine or on the Linux node, and neither `claude` CLI nor Ollama is
installed, so `gsd` can create a session but cannot call a model (verified: `gsd --mode json -p "..."`
exits 1 with a session record and no assistant message).

Pick ONE and set it before starting gsd:

```powershell
# Anthropic (subscription or API key)
setx ANTHROPIC_API_KEY "sk-ant-..."        # or: unset keys and use `claude` OAuth
# OpenAI / Gemini / Groq / Mistral / OpenRouter
setx OPENAI_API_KEY "sk-..."
setx GEMINI_API_KEY "..."
```
Inside the TUI you can also switch with `/model provider/model-id`.

## Start it manually (this is the command to remember)
gsd refuses to run from a global home directory, so always run it **inside a project folder**:

```powershell
cd C:\Users\Santiago\.unsloth\studio\sandbox\__LOCALID_x63XDwZ\planning
gsd                     # interactive TUI (recommended)
gsd -p "plan phase 01"  # one-shot print mode
gsd --mode json -p "..."# machine-readable
gsd --web               # browser UI at http://127.0.0.1:8080
gsd -c                  # resume most recent session
```
Useful flags: `--worktree [name]` (isolated git worktree), `--model <id>`, `--thinking <level>`,
`--session <path|id>`, `--no-session`.
