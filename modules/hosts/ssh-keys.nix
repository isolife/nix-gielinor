{ lib, ... }:

{
  # Public SSH keys, defined once. Host files use them as config.sshKeys.<name> (the flake-level config, not the host's).
  options.sshKeys = lib.mkOption {
    type = lib.types.attrsOf lib.types.str;
    default = { };
    description = "Public SSH keys by owner.";
  };

  config.sshKeys = {
    # The Mac's ~/.ssh/id_ed25519.pub: logs in on every server, signs git commits
    mac = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFValwqP4Dktx27I/TWRVbHE32jXq7oA4kOBg5fPYMvm";
    # iso on ops (VM110): builder and deployer
    ops = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHF34HuU0eCD9z33CUHE/8aN8WvRIVvU3gr07q5NXFT8 ops-iso@ops";
    # Hermes (LXC 108): ops as jump host, wizardtower's restricted mcp user
    hermes = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKJu5/NxnFhaK7fQn4Bthgcb/Y2wbxB51fUM1QRTPJdz hermes@hermesagent";
    # Varrock 
    varrock = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAJbQH/YUIc09FP4iuuuuFbOUUUVkYhe0JoGrDnbncVr iso@varrock";
  };
}
