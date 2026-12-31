default:
    @just --list

# Evaluate every host, run the stack checks
check:
    nix flake check

fmt:
    nix fmt

# Update all flake inputs and commit the lock file
up:
    nix flake update --commit-lock-file

# Create/edit secrets/<host>.yaml, encrypted for your age key and the host's SSH key
bootstrap host target="":
    bash scripts/bootstrap-secrets.sh {{host}} {{target}}

# Build and switch a host from ops. builder: local (default), target, ssh://user@builder, or sync
deploy host target="" builder="local":
    bash scripts/deploy.sh {{host}} "{{target}}" {{builder}}

# Mac: build this Mac without applying anything
mac-build host="lumbridge":
    nix build --no-link --print-out-paths .#darwinConfigurations.{{host}}.system

# Mac: build, show the package diff, ask, switch. Refuses while the checkout is behind GitHub
mac-switch host="lumbridge":
    git fetch -q
    @test "$(git rev-list --count 'HEAD..@{u}')" = 0 || { echo "Behind GitHub: git pull first."; exit 1; }
    nh darwin switch . -H {{host}} --ask

# NixOS desktop: build this PC without applying anything
os-build host="varrock":
    nix build --no-link --print-out-paths .#nixosConfigurations.{{host}}.config.system.build.toplevel

# NixOS desktop: build, show the package diff, ask, switch. Refuses while the checkout is behind GitHub
os-switch host="varrock":
    git fetch -q
    @test "$(git rev-list --count 'HEAD..@{u}')" = 0 || { echo "Behind GitHub: git pull first."; exit 1; }
    nh os switch . -H {{host}} --ask
