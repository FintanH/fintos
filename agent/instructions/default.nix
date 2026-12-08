# Global instructions for the coding agents in pi-vm: the shared rules
# (shared.md) followed by a short tool-specific part. Becomes pi's
# ~/.pi/agent/AGENTS.md and Claude Code's ~/.claude/CLAUDE.md.
let
  shared = builtins.readFile ./shared.md;
  with' = file: shared + "\n" + builtins.readFile file;
in {
  pi = with' ./pi.md;
  claude-code = with' ./claude-code.md;
}
