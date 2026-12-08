# Skills shared by the coding agents in pi-vm (pi and Claude Code).
#
# They live in a checkout on the host, edited there and shared into the VM
# at the same path through the ~/Developer virtiofs share (microvm/base.nix),
# so changes are live without a rebuild.
{
  devSkillsMount = "/home/fintohaps/Developer/AgentSkills";

  # Entries under devSkillsMount. Each is either one skill (a directory
  # with SKILL.md) or a collection (a directory containing skills).
  devSkillNames = [
    "obra/superpowers/skills"
    "mattpocock/skills"
    "trailofbits-curated"
    "radicle-dev/rust-tdd"
    "radicle-dev/rust-functional"
    "radicle-dev/rust-types"
    "radicle-dev/crdt-development"
    "radicle-dev/distributed-systems"
    "radicle-dev/git-internals"
    "radicle-dev/radicle-cobs"
    "Rust/rust-skills-rules"
    "personal/rust-study"
  ];
}
