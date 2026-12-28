{
  config,
  pkgs,
  lib,
  inputs,
  configName,
  currentUser,
  username,
  tpm,
  sbarluaPkg,
  gh-ghq-cd-pkg,
  rex-workspaces-pkg,
  ...
}:

let
  fontFamily = config.shared.fonts.main;
  fontSize = config.shared.fonts.size;
  # Generated on each host and kept out of 1Password so unattended agents are
  # not blocked on a locked vault. `make github-key` (GITHUB_KEY) creates it.
  githubSshKey = "${config.home.homeDirectory}/.ssh/id_ed25519";
  # Local-only, hand-drawn-style diagram generator (drives the ponchi skill).
  # Not in nixpkgs and has no flake, so build from source pinned to a release tag.
  ponchi = pkgs.rustPlatform.buildRustPackage {
    pname = "ponchi";
    version = "0.3.0";
    src = pkgs.fetchFromGitHub {
      owner = "cappyzawa";
      repo = "ponchi";
      rev = "37f668d9ae72b91722999117708963375d4ad873"; # v0.3.0
      hash = "sha256-zh32lJC4z9Xz0wBYnejueisPTbKCsWNVrvSsJPmzYsQ=";
    };
    cargoHash = "sha256-EYp0QlT/mL/U4/v9way9t0bMjhef+Z/Fxq+GMQU3byc=";
    # Skip the build-time test suite: it exercises the local HTTP server /
    # rendering and is slow (or hangs) in the Nix sandbox. We only need the binary.
    doCheck = false;
    meta = {
      description = "Local-only, hand-drawn-style diagram generator for aligning AI agents and humans";
      homepage = "https://github.com/cappyzawa/ponchi";
      mainProgram = "ponchi";
      platforms = lib.platforms.darwin;
    };
  };
  # Helix's built-in quint config expects this binary, but nixpkgs only ships the CLI.
  # Pinned to 0.19.0 because 0.21.0 is younger than the npm min-release-age policy.
  quint-language-server = pkgs.buildNpmPackage {
    pname = "quint-language-server";
    version = "0.19.0";
    src = pkgs.fetchFromGitHub {
      owner = "quint-co";
      repo = "quint";
      rev = "cd48c45ab17f524415f9d72df60d8c3c59c5e4cb"; # gitHead of the npm 0.19.0 release
      hash = "sha256-62A3Q+4xAq0c7sXtpWIOgLO+Y6DdGMKGHKyLVDD3oDY=";
    };
    sourceRoot = "source/vscode/quint-vscode/server";
    npmDepsHash = "sha256-BT5KN9E5aRUIJQR0zGlT00tDmRpS2oFF/yOdQOPIGgQ=";
    npmBuildScript = "compile";
    # Upstream resolves this type-only import through the monorepo's hoisted
    # vscode-languageclient, which the server's own lockfile does not include.
    postPatch = ''
      substituteInPlace src/complete.ts \
        --replace-fail "from 'vscode-languageclient'" "from 'vscode-languageserver'"
    '';
    meta = {
      description = "Language server for the Quint specification language";
      homepage = "https://github.com/quint-co/quint";
      mainProgram = "quint-language-server";
    };
  };
  # The skill ships in the extension's source tree, so taking it from the same
  # derivation keeps it version-matched with the installed `gh stack`.
  ghStackSkill = "${pkgs.gh-stack.src}/skills/gh-stack";
  # `gh skill install` records the installed version only in each SKILL.md,
  # inside a gitignored directory, so pin third-party skills here instead.
  quintSkillsSrc = pkgs.fetchFromGitHub {
    owner = "quint-co";
    repo = "quint";
    rev = "8f5ca049111972f3cb64e7b4e5c18e71275b4dd3"; # v0.35.0
    hash = "sha256-JUddMFMHoCHRcADCbGKNLz5FdfNpNVm8B9vx1UgNJaI=";
  };
  yomiyasuSrc = pkgs.fetchFromGitHub {
    owner = "nanaism";
    repo = "yomiyasu";
    rev = "c49d5f1bee91258e33e1febc3569c6c87be7669e"; # v3.2.3
    hash = "sha256-R/dPOsYefAw39uvr+jUcnfk2myUryOrh4PBwKlWBPXg=";
  };
  pinnedSkills = {
    gh-stack = ghStackSkill;
    quint-lang = "${quintSkillsSrc}/skills/quint-lang";
    quint-modeling = "${quintSkillsSrc}/skills/quint-modeling";
    quint-verification = "${quintSkillsSrc}/skills/quint-verification";
    yomiyasu = "${yomiyasuSrc}/skills/yomiyasu";
  };
  linkPinnedSkills =
    skillsDir:
    lib.concatStrings (
      lib.mapAttrsToList (name: src: ''
        link="${skillsDir}/${name}"
        # A real directory is a manual install; replacing it would delete local files.
        if [ -L "$link" ] || [ ! -e "$link" ]; then
          $DRY_RUN_CMD ln -sfn "${src}" "$link"
        else
          echo "warning: $link is not a symlink; remove it to use the pinned ${name} skill" >&2
        fi
      '') pinnedSkills
    );
  claudeMcpConfig =
    (pkgs.formats.json { }).generate "claude-mcp-config.json"
      config.shared.claudeMcpServers;
  codexMcpServers = lib.mapAttrs (
    _: server:
    let
      serverEnv = server.env or { };
      inheritedEnvVars = lib.attrNames (
        lib.filterAttrs (name: value: builtins.isString value && value == "\${${name}}") serverEnv
      );
      literalEnv = lib.filterAttrs (
        name: value: !(builtins.isString value && value == "\${${name}}")
      ) serverEnv;
    in
    builtins.removeAttrs server [
      "type"
      "env"
    ]
    // lib.optionalAttrs (literalEnv != { }) { env = literalEnv; }
    // lib.optionalAttrs (inheritedEnvVars != [ ]) { env_vars = inheritedEnvVars; }
  ) config.shared.claudeMcpServers;
  codexMcpConfig = (pkgs.formats.toml { }).generate "codex-mcp-config.toml" {
    mcp_servers = codexMcpServers;
  };
in
{
  imports = [
    ../modules/shared.nix
  ];

  # Akari theme
  akari = {
    enable = true;
    variant = "night";
    tmux = {
      iconNormal = "󱥸";
      iconPrefix = "";
    };
    starship.enable = false;
    lazygit.enable = false;
    gh-dash.enable = false;
    delta.enable = false;
  };
  home = {
    inherit username;
    homeDirectory = "/Users/${username}";

    # https://nixos.wiki/wiki/FAQ/When_do_I_update_stateVersion
    stateVersion = "24.11";

    # nixpkgs-unstable and home-manager master bump their release numbers
    # independently, so the check only fires while master lags behind a
    # nixpkgs branch-off.
    enableNixpkgsReleaseCheck = false;

    # Home directory files
    file.".yamlfmt".source = ../../config/yamlfmt/config.yaml;
    file.".hammerspoon" = {
      source = ../../config/hammerspoon;
      recursive = true;
    };

    # Session PATH (declarative PATH management)
    sessionPath = [
      "$HOME/bin"
      "$HOME/go/bin"
      "$HOME/.cargo/bin"
      "$HOME/.local/bin"
      "$HOME/.krew/bin"
      "$HOME/.gem/ruby/bin"
      "$HOME/.claude/bin"
      "$HOME/.npm-global/bin"
    ];

    packages = with pkgs; [
      # Core utilities
      jq # JSON processor
      fd # Better find
      eza # Better ls
      ripgrep # Better grep
      gnused # GNU sed
      wget # HTTP client

      # Development tools
      ghq # Repository manager
      rex-workspaces-pkg # Git worktrees as Rex tabs
      # Helix is managed by programs.helix

      # Nix tools
      nix-prefetch-github # Get sha256 for fetchFromGitHub

      # Languages (for Helix)
      go
      deno
      zig
      ruby_3_4 # Ruby
      rustup # Rust toolchain manager
      tree-sitter # Parser generator for Helix grammars

      # Language servers (for Helix)
      gopls # Go
      yaml-language-server # YAML
      taplo # TOML
      bash-language-server # Bash
      typescript-language-server # TypeScript/JavaScript
      vscode-langservers-extracted # JSON, HTML, CSS
      lua-language-server # Lua
      zls # Zig
      quint-language-server # Quint

      # Formatters and linters (for Helix)
      (lib.lowPrio gotools) # goimports (lowPrio to avoid bundle conflict with Ruby)
      shfmt # Shell
      shellcheck # Shell linter
      yamlfmt # YAML
      prettier # Multi-format (JSON, Markdown, CSS, HTML)

      # Additional development tools
      colima # Container runtime
      docker # Docker CLI
      docker-buildx # Docker buildx plugin
      kind # Kubernetes in Docker
      kubectl # Kubernetes CLI
      kubernetes-helm # Kubernetes package manager
      kustomize # Kubernetes configuration customization
      nodejs # Node.js
      pnpm # pnpm package manager
      protobuf # Protocol Buffers compiler (protoc)
      grpcurl # gRPC client for testing
      uv # Python package manager (provides uvx)
      yq-go # YAML processor
      ponchi # Hand-drawn-style diagram generator (ponchi skill)
      golangci-lint # Go linter
      goreleaser # Go release tool
      bacon # Rust background compiler

      # Security and credentials
      aws-vault # AWS credential vault
      awscli2 # AWS CLI
      google-cloud-sdk # Google Cloud CLI (gcloud command)
      gnupg # GnuPG (gpg command)
      _1password-cli # 1Password CLI (op command)
    ];

    activation = {
      # Merge MCP servers into ~/.claude.json (user-scope MCP config)
      updateClaudeMcp = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        if [ -f "$HOME/.claude.json" ]; then
          tmp=$(mktemp)
          ${pkgs.jq}/bin/jq --slurpfile mcp ${claudeMcpConfig} '.mcpServers = $mcp[0]' "$HOME/.claude.json" > "$tmp"
          $DRY_RUN_CMD mv "$tmp" "$HOME/.claude.json"
        fi
      '';

      # Claude Code installation via official installer.
      # Install only when claude is missing; the CLI self-updates, so it must
      # not be reinstalled on every switch. The installer now places the binary
      # in ~/.local/bin (older builds used ~/.claude/bin), so probe PATH instead
      # of a fixed path.
      installClaude = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        if ! PATH="$HOME/.local/bin:$HOME/.claude/bin:$PATH" command -v claude >/dev/null 2>&1; then
          $DRY_RUN_CMD /usr/bin/curl -fsSL https://claude.ai/install.sh | PATH="/usr/bin:/bin:$PATH" bash
        fi
      '';

      # Setup Claude config files (settings, CLAUDE.md, rules, skills, agents)
      setupClaude = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        REPO_ROOT="${config.home.homeDirectory}/ghq/src/github.com/cappyzawa/nix-config"
        CLAUDE_DIR="$HOME/.claude"
        HOST="${configName}"
        SETTINGS_SECRETS="${config.home.homeDirectory}/.config/nix-config-local/claude-settings-secrets.json"

        $DRY_RUN_CMD mkdir -p "$CLAUDE_DIR"

        # settings.json - written as a writable file (not a symlink) so Claude Code can
        # persist toggle states (e.g. voice) without dirtying the git working tree.
        # Three layers: the repo base, an optional per-host override, and an optional
        # secrets file from outside the repo. The secrets file may carry only `env`, so a
        # stray key in it cannot quietly relax `permissions` or replace a hook.
        #
        # A token belongs in settings rather than a shell rc file because Claude Code puts
        # `env` into its own process environment before expanding the placeholders in MCP
        # server definitions, and the desktop app is launched by launchd, which reads no rc
        # file. Reading the secrets file here at activation time keeps the value out of the
        # world-readable Nix store.
        (
          host_src="$REPO_ROOT/hosts/$HOST/claude-settings.json"
          [ -f "$host_src" ] || host_src=/dev/null

          secrets_src="$SETTINGS_SECRETS"
          if [ -f "$secrets_src" ]; then
            secrets_mode=$(/usr/bin/stat -f '%Lp' "$secrets_src")
            case "$secrets_mode" in
              400 | 600) ;;
              *)
                echo "setupClaude: $secrets_src holds a token and must be mode 400 or 600, found $secrets_mode" >&2
                exit 1
                ;;
            esac
          else
            secrets_src=/dev/null
          fi

          # Stage in the destination directory so the final move is a rename rather than a
          # copy across volumes, and trap the token-bearing file so no exit path leaves it
          # behind - including a dry run, where the move itself is skipped.
          if [ -d "$CLAUDE_DIR" ]; then
            settings_tmp=$(mktemp "$CLAUDE_DIR/.settings.json.XXXXXX")
          else
            settings_tmp=$(mktemp)
          fi
          trap 'rm -f "$settings_tmp"' EXIT HUP INT TERM
          chmod 600 "$settings_tmp"

          ${pkgs.jq}/bin/jq -n \
            --slurpfile base "$REPO_ROOT/config/claude/settings.json" \
            --slurpfile host "$host_src" \
            --slurpfile secrets "$secrets_src" \
            '
              $base[0] as $b |
              ($host[0] // {}) as $h |
              ($secrets[0] // {}) as $s |
              if (($s | keys) - ["env"]) != [] then
                error("secrets file may contain only env")
              else . end |
              ($b * $h)
              | .permissions.allow = ($b.permissions.allow + ($h.permissions.allow // []))
              | .permissions.deny = (($b.permissions.deny // []) + ($h.permissions.deny // []))
              | .env = (($b.env // {}) * ($h.env // {}) * ($s.env // {}))
            ' > "$settings_tmp"

          # An MCP placeholder that nothing expands is passed through verbatim, so the
          # server sends the placeholder text itself as the credential and the remote API
          # answers unauthorized. That reads as a broken connection rather than a missing
          # secret, so name the unresolved variables while the switch output is in view.
          # The check itself must never gate a switch, so a failure here is reported and
          # then dropped rather than propagated to `set -e`.
          if ! unresolved=$(
            ${pkgs.jq}/bin/jq -r --slurpfile settings "$settings_tmp" '
              ($settings[0].env // {}) as $env
              | [ .[] | .env // {} | to_entries[]
                  | select(.value | type == "string")
                  | select(.value | test("^\\$\\{[A-Za-z_][A-Za-z0-9_]*\\}$"))
                  | .value[2:-1] ]
              | unique
              | map(select(. as $name | $env | has($name) | not))
              | .[]
            ' ${claudeMcpConfig} 2>&1
          ); then
            echo "setupClaude: MCP placeholder check failed: $unresolved" >&2
            unresolved=""
          fi
          if [ -n "$unresolved" ]; then
            echo "setupClaude: MCP placeholders with no settings env entry: $(echo "$unresolved" | tr '\n' ' ')" >&2
            echo "setupClaude: they expand only if the process environment supplies them; see $SETTINGS_SECRETS" >&2
          fi

          $DRY_RUN_CMD mv -f "$settings_tmp" "$CLAUDE_DIR/settings.json"
        )

        # CLAUDE.md - Claude instructions + host-specific + Claude-only local import.
        tmp=$(mktemp)
        cat "$REPO_ROOT/config/claude/CLAUDE.md" > "$tmp"
        if [ -f "$REPO_ROOT/hosts/$HOST/agent-instructions.md" ]; then
          printf '\n' >> "$tmp"
          cat "$REPO_ROOT/hosts/$HOST/agent-instructions.md" >> "$tmp"
        fi
        printf '\n\n## Local\n\n@~/.claude/CLAUDE.local.md\n' >> "$tmp"
        $DRY_RUN_CMD mv "$tmp" "$CLAUDE_DIR/CLAUDE.md"

        # Custom output styles retired in favour of the built-in one; drop the
        # directory earlier revisions generated so the stale style stops loading.
        $DRY_RUN_CMD rm -rf "$CLAUDE_DIR/output-styles"

        # rules - symlink directory. Earlier revisions also deployed rule bodies
        # to ~/.agents/rules for Codex; those symlinks now dangle.
        rm -rf "$CLAUDE_DIR/rules" "$HOME/.agents/rules"
        ln -sfn "$REPO_ROOT/config/claude/rules" "$CLAUDE_DIR/rules"

        # skills - symlink directory
        rm -rf "$CLAUDE_DIR/skills"
        ln -sfn "$REPO_ROOT/config/claude/skills" "$CLAUDE_DIR/skills"

        # Mods retired; drop the link earlier revisions created, which now dangles.
        $DRY_RUN_CMD rm -rf "$CLAUDE_DIR/mods"

        # agent-browser ships its skill with the CLI so the two stay version-matched.
        # Point at the brew-managed stable path, not `agent-browser skills path`
        # (that returns a version-pinned Cellar path and goes stale on upgrade).
        AB_SKILL="/opt/homebrew/opt/agent-browser/libexec/lib/node_modules/agent-browser/skills/agent-browser"
        AB_LINK="$REPO_ROOT/config/claude/skills/agent-browser"
        if [ -d "$AB_SKILL" ]; then
          # Never touch a real directory: an older commit still tracks files here
          if [ ! -e "$AB_LINK" ] || [ -L "$AB_LINK" ]; then
            $DRY_RUN_CMD ln -sfn "$AB_SKILL" "$AB_LINK"
          fi
        elif [ -L "$AB_LINK" ]; then
          $DRY_RUN_CMD rm -f "$AB_LINK"
        fi
        ${linkPinnedSkills "$REPO_ROOT/config/claude/skills"}

        # agents - global and host-specific definitions merged per file. Either
        # source directory may be absent; an unmatched glob would otherwise
        # produce a dangling "*" symlink.
        rm -rf "$CLAUDE_DIR/agents"
        mkdir -p "$CLAUDE_DIR/agents"
        for src_dir in "$REPO_ROOT/config/claude/agents" "$REPO_ROOT/hosts/$HOST/claude-agents"; do
          [ -d "$src_dir" ] || continue
          for f in "$src_dir"/*; do
            [ -e "$f" ] || continue
            ln -sf "$f" "$CLAUDE_DIR/agents/$(basename "$f")"
          done
        done
      '';

      # Setup Codex config while preserving runtime-managed state such as
      # trusted projects, plugin toggles, and migration notices.
      setupCodex = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        REPO_ROOT="${config.home.homeDirectory}/ghq/src/github.com/cappyzawa/nix-config"
        CODEX_DIR="$HOME/.codex"
        HOST="${configName}"

        AGENT_SKILLS_DIR="$HOME/.agents/skills"

        $DRY_RUN_CMD mkdir -p "$CODEX_DIR" "$CODEX_DIR/rules" "$AGENT_SKILLS_DIR"

        runtime_json=$(mktemp)
        base_json=$(mktemp)
        mcp_json=$(mktemp)
        host_json=$(mktemp)
        merged_json=$(mktemp)
        merged_toml=$(mktemp)

        if [ -f "$CODEX_DIR/config.toml" ]; then
          ${pkgs.yq-go}/bin/yq -p toml -o json "$CODEX_DIR/config.toml" > "$runtime_json"
        else
          printf '{}\n' > "$runtime_json"
        fi
        ${pkgs.yq-go}/bin/yq -p toml -o json "$REPO_ROOT/config/codex/config.toml" > "$base_json"
        ${pkgs.yq-go}/bin/yq -p toml -o json ${codexMcpConfig} > "$mcp_json"
        if [ -f "$REPO_ROOT/hosts/$HOST/codex-config.toml" ]; then
          ${pkgs.yq-go}/bin/yq -p toml -o json "$REPO_ROOT/hosts/$HOST/codex-config.toml" > "$host_json"
        else
          printf '{}\n' > "$host_json"
        fi

        ${pkgs.jq}/bin/jq -s '
          .[0] as $runtime | .[1] as $base | .[2] as $mcp | .[3] as $host |
          ($runtime * $base * $host) | .mcp_servers = $mcp.mcp_servers
        ' "$runtime_json" "$base_json" "$mcp_json" "$host_json" > "$merged_json"
        ${pkgs.yq-go}/bin/yq -p json -o toml "$merged_json" > "$merged_toml"
        $DRY_RUN_CMD mv "$merged_toml" "$CODEX_DIR/config.toml"
        rm -f "$runtime_json" "$base_json" "$mcp_json" "$host_json" "$merged_json" "$merged_toml"

        keybindings_json=$(mktemp)
        if [ -f "$CODEX_DIR/keybindings.json" ]; then
          ${pkgs.jq}/bin/jq --slurpfile managed "$REPO_ROOT/config/codex/keybindings.json" '
            map(select(.command as $command | $managed[0] | all(.command != $command))) + $managed[0]
          ' "$CODEX_DIR/keybindings.json" > "$keybindings_json"
        else
          cp "$REPO_ROOT/config/codex/keybindings.json" "$keybindings_json"
        fi
        $DRY_RUN_CMD mv "$keybindings_json" "$CODEX_DIR/keybindings.json"

        # AGENTS.md - Codex instructions + host-specific context.
        if [ -f "$REPO_ROOT/hosts/$HOST/agent-instructions.md" ]; then
          tmp=$(mktemp)
          cat "$REPO_ROOT/config/codex/AGENTS.md" > "$tmp"
          printf '\n' >> "$tmp"
          cat "$REPO_ROOT/hosts/$HOST/agent-instructions.md" >> "$tmp"
          $DRY_RUN_CMD mv "$tmp" "$CODEX_DIR/AGENTS.md"
        else
          $DRY_RUN_CMD cp -fL "$REPO_ROOT/config/codex/AGENTS.md" "$CODEX_DIR/AGENTS.md"
        fi

        # Keep mutable or externally installed entries and replace only the
        # names managed by this repository.
        for f in "$REPO_ROOT/config/codex/rules"/*.rules; do
          $DRY_RUN_CMD ln -sfn "$f" "$CODEX_DIR/rules/$(basename "$f")"
        done
        ${linkPinnedSkills "$REPO_ROOT/config/codex/skills"}
        # Codex reads user skills from ~/.agents/skills; $CODEX_HOME/skills is
        # its deprecated location. Other tools install real directories here too.
        for f in "$REPO_ROOT/config/codex/skills"/*; do
          link="$AGENT_SKILLS_DIR/$(basename "$f")"
          if [ -L "$link" ] || [ ! -e "$link" ]; then
            $DRY_RUN_CMD ln -sfn "$f" "$link"
          else
            echo "warning: $link is not a symlink; remove it to use the repository skill" >&2
          fi
        done
        # Earlier activations linked the same skills into the deprecated location.
        for link in "$CODEX_DIR/skills"/*; do
          [ -L "$link" ] || continue
          case "$(readlink "$link")" in
            "$REPO_ROOT/config/codex/skills/"*) $DRY_RUN_CMD rm -f "$link" ;;
          esac
        done
        # Entries removed from this repository leave their links dangling. The
        # agents directory link predates dropping the Codex roles and matches no
        # per-entry prefix, so it is removed by name.
        if [ -L "$CODEX_DIR/agents/nix-config" ]; then
          $DRY_RUN_CMD rm -f "$CODEX_DIR/agents/nix-config"
        fi
        for dir in "$CODEX_DIR/agents" "$CODEX_DIR/rules" "$AGENT_SKILLS_DIR"; do
          for link in "$dir"/*; do
            [ -L "$link" ] && [ ! -e "$link" ] || continue
            case "$(readlink "$link")" in
              "$REPO_ROOT/config/codex/"*) $DRY_RUN_CMD rm -f "$link" ;;
            esac
          done
        done
      '';

      # SbarLua installation (symlink to expected location)
      sbarluaSetup = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        mkdir -p $HOME/.local/share/sketchybar_lua
        ln -sf ${sbarluaPkg}/lib/sketchybar_lua/sketchybar.so $HOME/.local/share/sketchybar_lua/sketchybar.so
      '';

      # Rustup initialization
      rustupSetup = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        if command -v rustup >/dev/null 2>&1; then
          # Install stable toolchain if not already installed
          if ! $DRY_RUN_CMD rustup toolchain list | grep -q stable; then
            $DRY_RUN_CMD rustup default stable
          fi

          # Install rust-analyzer component
          $DRY_RUN_CMD rustup component add rust-analyzer
        fi
      '';

      # npm user config (~/.npmrc): upsert specific keys without touching
      # auth tokens / scoped registries that external tools (e.g. gcloud
      # google-artifactregistry-auth) write to the same file.
      npmSecurityConfig = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        $DRY_RUN_CMD ${pkgs.nodejs}/bin/npm config set min-release-age 7 --location=user
        $DRY_RUN_CMD ${pkgs.nodejs}/bin/npm config set registry https://npm.flatt.tech --location=user
      '';
    };
  };

  # Disable manpages to avoid builtins.toFile warning with Determinate Nix
  # See: https://github.com/nix-community/home-manager/issues/7935
  manual.manpages.enable = false;

  # Services
  services = {
    # Colima container runtime
    colima = {
      enable = true;
      profiles = {
        # aarch64 profile (Apple Silicon native)
        docker-build-aarch64 = {
          isService = false; # Manual start/stop (not auto-start)
          isActive = false; # Don't set as active context (manual switching)
          settings = {
            cpu = 4;
            memory = 8;
            disk = 100;
            arch = "aarch64";
            runtime = "docker";
            vmType = "vz";
            rosetta = true;
            kubernetes.enabled = false;
            network = {
              address = false;
              mode = "shared";
            };
            mountType = "virtiofs";
            mounts = [
              {
                location = "~/ghq/src";
                writable = true;
              }
            ];
          };
        };
        # x86_64 profile (AMD64 emulation)
        docker-build-amd64 = {
          isService = false; # Manual start/stop (not auto-start)
          isActive = false; # Don't set as active context (manual switching)
          settings = {
            cpu = 4;
            memory = 8;
            disk = 100;
            arch = "x86_64";
            runtime = "docker";
            vmType = "vz";
            rosetta = true;
            kubernetes.enabled = false;
            network = {
              address = false;
              mode = "shared";
            };
            mountType = "virtiofs";
            mounts = [
              {
                location = "~/ghq/src";
                writable = true;
              }
            ];
          };
        };
      };
    };
  };

  programs = {
    # Let Home Manager manage itself
    home-manager.enable = true;

    # AeroSpace window manager
    aerospace = {
      enable = true;
      settings = {
        # Basic settings
        "config-version" = 2;

        # Configure environment for exec commands
        exec = {
          inherit-env-vars = true;
          env-vars = {
            PATH = "/etc/profiles/per-user/${config.home.username}/bin:/opt/homebrew/bin:\${PATH}";
          };
        };

        # Start JankyBorders and SketchyBar after startup
        "after-startup-command" = [
          "exec-and-forget /opt/homebrew/bin/borders"
          "exec-and-forget /opt/homebrew/bin/sketchybar"
          "exec-and-forget open -a Slack"
        ];

        # Normalizations
        "enable-normalization-flatten-containers" = true;
        "enable-normalization-opposite-orientation-for-nested-containers" = true;

        # Layout settings
        "accordion-padding" = 30;
        "default-root-container-layout" = "tiles";
        "default-root-container-orientation" = "auto";

        # Mouse follows focus when focused monitor changes
        "on-focused-monitor-changed" = [ "move-mouse monitor-lazy-center" ];

        # Notify SketchyBar about workspace change
        "exec-on-workspace-change" = [
          "/bin/bash"
          "-c"
          "sketchybar --trigger aerospace_workspace_change FOCUSED_WORKSPACE=$AEROSPACE_FOCUSED_WORKSPACE"
        ];

        # Gaps between windows
        gaps = {
          inner = {
            horizontal = 8;
            vertical = 8;
          };
          outer = {
            left = 8;
            bottom = 8;
            top = [
              { monitor."DELL U2723QE" = 52; }
              8
            ];
            right = 8;
          };
        };

        # Window rules
        "on-window-detected" = [
          {
            "if"."app-id" = config.shared.mainApp.bundleId;
            run = "move-node-to-workspace 1";
          }
          {
            "if" = {
              "app-id" = "com.google.Chrome";
              "window-title-regex-substring" = "PiP";
            };
            run = "layout floating";
          }
          {
            "if"."app-id" = "com.google.Chrome";
            run = "move-node-to-workspace 9";
          }
          {
            "if"."app-id" = "com.tinyspeck.slackmacgap";
            run = "move-node-to-workspace 2";
          }
          {
            "if"."app-id" = "jp.naver.line.mac";
            run = "move-node-to-workspace 2";
          }
          {
            "if"."app-id" = "us.zoom.xos";
            run = "move-node-to-workspace 3";
          }
          {
            "if"."app-id" = "com.chocoford.excalidraw";
            run = "move-node-to-workspace 7";
          }
          {
            "if"."app-id" = "md.obsidian";
            run = "move-node-to-workspace 8";
          }
          {
            "if"."app-id" = "com.amazon.Lassen";
            run = "move-node-to-workspace 4";
          }
        ];

        # Main binding mode
        mode.main.binding = {
          # Layout
          "alt-slash" = "layout tiles horizontal vertical";
          "alt-comma" = "layout accordion horizontal vertical";

          # Focus (vim-style, ignore floating windows)
          "alt-h" = "focus --ignore-floating left";
          "alt-j" = "focus --ignore-floating down";
          "alt-k" = "focus --ignore-floating up";
          "alt-l" = "focus --ignore-floating right";

          # Focus floating window (Chrome PiP)
          "alt-f" = ''
            exec-and-forget
            id=$(aerospace list-windows --workspace focused --format '%{window-id}|%{window-title}' | grep 'PiP' | head -1 | cut -d'|' -f1)
            if [ -n "$id" ]; then
                aerospace focus --window-id "$id"
            fi
          '';

          # Move window (vim-style)
          "alt-shift-h" = "move left";
          "alt-shift-j" = "move down";
          "alt-shift-k" = "move up";
          "alt-shift-l" = "move right";

          # Resize
          "alt-minus" = "resize smart -50";
          "alt-equal" = "resize smart +50";

          # Workspaces (1-9)
          "alt-1" = "workspace 1";
          "alt-2" = "workspace 2";
          "alt-3" = "workspace 3";
          "alt-4" = "workspace 4";
          "alt-5" = "workspace 5";
          "alt-6" = "workspace 6";
          "alt-7" = "workspace 7";
          "alt-8" = "workspace 8";
          "alt-9" = "workspace 9";

          # Move window to workspace
          "alt-shift-1" = "move-node-to-workspace 1";
          "alt-shift-2" = "move-node-to-workspace 2";
          "alt-shift-3" = "move-node-to-workspace 3";
          "alt-shift-4" = "move-node-to-workspace 4";
          "alt-shift-5" = "move-node-to-workspace 5";
          "alt-shift-6" = "move-node-to-workspace 6";
          "alt-shift-7" = "move-node-to-workspace 7";
          "alt-shift-8" = "move-node-to-workspace 8";
          "alt-shift-9" = "move-node-to-workspace 9";

          # Toggle Chrome between current workspace and workspace 9
          "alt-o" = ''
            exec-and-forget
            current_ws=$(aerospace list-workspaces --focused)
            info=$(aerospace list-windows --all --format '%{window-id}|%{app-name}|%{workspace}' | grep "Google Chrome" | head -1)
            id=$(echo "$info" | awk -F'|' '{print $1}')
            ws=$(echo "$info" | awk -F'|' '{print $3}')
            if [ -n "$id" ]; then
                if [ "$ws" = "$current_ws" ]; then
                    aerospace move-node-to-workspace --window-id "$id" 9
                else
                    aerospace move-node-to-workspace --window-id "$id" "$current_ws"
                    osascript -e 'tell application "Google Chrome" to activate'
                fi
                sleep 0.1
                /opt/homebrew/bin/sketchybar --trigger aerospace_workspace_change FOCUSED_WORKSPACE=$(aerospace list-workspaces --focused)
            fi
          '';

          # Toggle Slack between current workspace and workspace 2
          "alt-i" = ''
            exec-and-forget
            current_ws=$(aerospace list-workspaces --focused)
            info=$(aerospace list-windows --all --format '%{window-id}|%{app-name}|%{workspace}' | grep "Slack" | head -1)
            id=$(echo "$info" | awk -F'|' '{print $1}')
            ws=$(echo "$info" | awk -F'|' '{print $3}')
            if [ -n "$id" ]; then
                if [ "$ws" = "$current_ws" ]; then
                    aerospace move-node-to-workspace --window-id "$id" 2
                else
                    aerospace move-node-to-workspace --window-id "$id" "$current_ws"
                    osascript -e 'tell application "Slack" to activate'
                fi
                sleep 0.1
                /opt/homebrew/bin/sketchybar --trigger aerospace_workspace_change FOCUSED_WORKSPACE=$(aerospace list-workspaces --focused)
            fi
          '';

          # Workspace navigation
          "alt-tab" = "workspace-back-and-forth";
          "alt-shift-tab" = "move-workspace-to-monitor --wrap-around next";

          # Service mode
          "alt-shift-semicolon" = "mode service";
        };

        # Service binding mode
        mode.service.binding = {
          esc = [
            "reload-config"
            "mode main"
          ];
          r = [
            "flatten-workspace-tree"
            "mode main"
          ];
          f = [
            "layout floating tiling"
            "mode main"
          ];
          backspace = [
            "close-all-windows-but-current"
            "mode main"
          ];

          "alt-shift-h" = [
            "join-with left"
            "mode main"
          ];
          "alt-shift-j" = [
            "join-with down"
            "mode main"
          ];
          "alt-shift-k" = [
            "join-with up"
            "mode main"
          ];
          "alt-shift-l" = [
            "join-with right"
            "mode main"
          ];
        };
      };
    };

    # GitHub CLI
    gh = {
      enable = true;
      extensions = [
        gh-ghq-cd-pkg
        pkgs.gh-stack
      ];
      settings = {
        version = "1";
        git_protocol = "https";
        prompt = "enabled";
        expiring_credentials = "enabled";
        aliases = {
          co = "pr checkout";
          cd = "ghq-cd";
        };
      };
    };

    starship = {
      enable = true;
      settings = lib.recursiveUpdate (lib.importTOML ../../config/starship/palette.toml) {
        add_newline = true;
        palette = "custom";

        os = {
          disabled = true;
          symbols = {
            Alpaquita = " ";
            Alpine = " ";
            AlmaLinux = " ";
            Amazon = " ";
            Android = " ";
            AOSC = " ";
            Arch = " ";
            Artix = " ";
            CachyOS = " ";
            CentOS = " ";
            Debian = " ";
            DragonFly = " ";
            Elementary = " ";
            Emscripten = " ";
            EndeavourOS = " ";
            Fedora = " ";
            FreeBSD = " ";
            Garuda = "󰛓 ";
            Gentoo = " ";
            HardenedBSD = "󰞌 ";
            Illumos = "󰈸 ";
            Ios = "󰀷 ";
            Kali = " ";
            Linux = " ";
            Mabox = " ";
            Macos = " ";
            Manjaro = " ";
            Mariner = " ";
            MidnightBSD = " ";
            Mint = " ";
            NetBSD = " ";
            NixOS = " ";
            Nobara = " ";
            OpenBSD = "󰈺 ";
            openSUSE = " ";
            OracleLinux = "󰌷 ";
            Pop = " ";
            Raspbian = " ";
            Redhat = " ";
            RedHatEnterprise = " ";
            RockyLinux = " ";
            Redox = "󰀘 ";
            Solus = "󰠳 ";
            SUSE = " ";
            Ubuntu = " ";
            Unknown = " ";
            Void = " ";
            Windows = "󰍲 ";
            Zorin = " ";
          };
        };

        kubernetes = {
          symbol = "󱃾 ";
          disabled = false;
        };
        docker_context.disabled = true;
        directory = {
          truncation_length = 2;
          read_only = "󱧵 ";
          read_only_style = "";
        };
        git_branch.symbol = " ";
        git_status = {
          conflicted = "=";
          up_to_date = "";
          untracked = "?\${count}";
          stashed = "\\$\${count}";
          modified = "!\${count}";
          staged = "+\${count}";
          renamed = "»";
          deleted = "✘";
          ahead = "⇡\${count}";
          diverged = "⇕⇡\${ahead_count}⇣\${behind_count}";
          behind = "⇣\${count}";
        };
        aws = {
          symbol = " ";
          disabled = false;
        };
        nodejs.symbol = "󰎙 ";
        dotnet.symbol = " ";
        python.symbol = " ";
        java.symbol = " ";
        c.symbol = " ";
        golang.symbol = " ";
        lua = {
          symbol = " ";
          disabled = true;
        };
        terraform.symbol = "󱁢 ";
        fill = {
          symbol = "─";
          style = "fg:border";
        };
        cmd_duration.min_time = 500;
        shell = {
          unknown_indicator = "shell";
          powershell_indicator = "powershell";
          bash_indicator = "bash";
          zsh_indicator = "zsh";
          fish_indicator = "fish";
          disabled = true;
        };
        time = {
          time_format = "%H:%M";
          disabled = true;
        };
        username = {
          show_always = true;
          disabled = true;
        };
        character = {
          success_symbol = "[](bold green)";
          error_symbol = "[](bold red)";
          vicmd_symbol = "[](bold yellow)";
        };
        package.symbol = "󰏗 ";
        rust.symbol = "󱘗 ";
        gcloud.symbol = " ";
        nix_shell.symbol = " ";
        # Claude Code statusline modules
        profiles.claude-code = "$directory$git_branch| $claude_model| $claude_context";
        claude_model = {
          format = "[\$symbol\$model](\$style) ";
          symbol = "󰚩 ";
          style = "bold purple";
        };
        claude_context = {
          format = "[\$gauge \$percentage](\$style) ";
          gauge_width = 8;
          display = [
            {
              threshold = 0;
              style = "bold green";
              hidden = true;
            }
            {
              threshold = 30;
              style = "bold green";
              hidden = false;
            }
            {
              threshold = 60;
              style = "bold yellow";
              hidden = false;
            }
            {
              threshold = 80;
              style = "bold red";
              hidden = false;
            }
          ];
        };
        claude_cost.disabled = true;
      };
    };

    ssh = {
      enable = true;
      enableDefaultConfig = false;
      includes = [ "~/.colima/ssh_config" ];
      settings = {
        "github.com" = {
          IdentityAgent = "none";
          IdentityFile = githubSshKey;
          IdentitiesOnly = true;
        };
        "*".IdentityAgent = "\"~/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock\"";
      };
    };

    # Direnv
    direnv = {
      enable = true;
      nix-direnv.enable = true;
    };

    # Git
    git = {
      enable = true;
      signing = {
        format = "ssh";
        key = githubSshKey;
        signer = "/usr/bin/ssh-keygen";
        signByDefault = true;
      };
      ignores = [
        ".idea/*"
        ".envrc"
        ".go-version"
        ".node-version"
        ".DS_Store"
        ".claude/"
        "CLAUDE.md"
        "CLAUDE.local.md"
        ".playwright-mcp/"
      ];
      settings = {
        alias = {
          cm = "checkout main";
          graph = "log --graph --date-order -C -M --pretty=format:\"<%h> %ad [%an] %Cgreen%d%Creset %s\" --all --date=short";
          undo = "reset --soft HEAD^";
        };
        ghq = {
          root = "~/ghq/src";
          afterClone = "git submodule update --init --recursive";
        };
        merge.conflictstyle = "diff3";
        pull.rebase = true;
        init.defaultBranch = "main";
        core.ignorecase = false;
        credential.helper = "cache --timeout=3600";
        gpg.ssh.allowedSignersFile = "${config.xdg.configHome}/git/allowed_signers";
        include.path = "~/.gitconfig.local";
      };
    };

    # Bat (theme is managed by akari-theme module)
    bat = {
      enable = true;
      config = {
        color = "always";
      };
    };

    # Helix editor (theme is managed by akari-theme module)
    helix = {
      enable = true;
      defaultEditor = false; # Using sessionVariables for EDITOR
      settings = {
        theme = "akari-night";
        editor = {
          true-color = true;
          cursorline = true;
          color-modes = true;
          auto-completion = true;
          auto-save = true;
          auto-format = true;
          auto-pairs = true;
          end-of-line-diagnostics = "hint";
          clipboard-provider = "pasteboard";
          mouse = false;
          statusline = {
            left = [
              "mode"
              "spinner"
              "version-control"
            ];
            center = [ "file-name" ];
            right = [
              "diagnostics"
              "selections"
              "position"
              "file-encoding"
              "file-type"
            ];
            separator = "│";
          };
          lsp = {
            display-messages = true;
            auto-signature-help = true;
            display-inlay-hints = false;
            display-signature-help-docs = true;
            snippets = true;
            goto-reference-include-declaration = true;
          };
          cursor-shape = {
            insert = "bar";
            normal = "block";
            select = "underline";
          };
          file-picker = {
            hidden = false;
            follow-symlinks = true;
            deduplicate-links = true;
            parents = true;
            ignore = true;
            git-ignore = true;
            git-global = true;
            git-exclude = true;
          };
          search = {
            smart-case = true;
            wrap-around = true;
          };
          whitespace.render = "none";
          gutters.layout = [
            "diff"
            "diagnostics"
            "line-numbers"
            "spacer"
          ];
          soft-wrap.enable = false;
        };
        keys = {
          normal = {
            p = "paste_clipboard_after";
            P = "paste_clipboard_before";
            y = "yank_to_clipboard";
            Y = "yank_joined_to_clipboard";
            d = [
              "yank_to_clipboard"
              "delete_selection_noyank"
            ];
            b = ":echo %sh{git blame --date=short -L %{cursor_line},+1 %{buffer_name} | cut -d' ' -f1-4 | sed 's/$/)/g'}";
            B = ":echo %sh{git show --no-patch --format='%h (%an: %ar): %s' $(git blame -p %{buffer_name} -L%{cursor_line},+1 | head -1 | cut -d' ' -f1)}";
          };
          select = {
            p = "paste_clipboard_after";
            P = "paste_clipboard_before";
            y = "yank_to_clipboard";
            Y = "yank_joined_to_clipboard";
            R = "replace_selections_with_clipboard";
            d = [
              "yank_to_clipboard"
              "delete_selection_noyank"
            ];
          };
          insert = {
            j.j = "normal_mode";
          };
        };
      };
      languages = {
        use-grammars = {
          except = [
            "hare"
            "wgsl"
          ];
        };
        language = [
          # Go
          {
            name = "go";
            scope = "source.go";
            file-types = [ "go" ];
            roots = [
              "go.work"
              "go.mod"
            ];
            auto-format = true;
            comment-token = "//";
            language-servers = [ "gopls" ];
            formatter = {
              command = "goimports";
            };
            indent = {
              tab-width = 4;
              unit = "\t";
            };
          }
          # Rust
          {
            name = "rust";
            scope = "source.rust";
            roots = [
              "Cargo.toml"
              "Cargo.lock"
            ];
            auto-format = true;
            language-servers = [ "rust-analyzer" ];
          }
          # YAML
          {
            name = "yaml";
            scope = "source.yaml";
            file-types = [
              "yml"
              "yaml"
            ];
            comment-token = "#";
            language-servers = [ "yaml-language-server" ];
            formatter = {
              command = "yamlfmt";
              args = [ "-" ];
            };
            auto-format = true;
            indent = {
              tab-width = 2;
              unit = "  ";
            };
          }
          # JSON
          {
            name = "json";
            scope = "source.json";
            file-types = [ "json" ];
            language-servers = [ "vscode-json-language-server" ];
            formatter = {
              command = "prettier";
              args = [
                "--stdin-filepath"
                "file.json"
              ];
            };
            auto-format = true;
            indent = {
              tab-width = 2;
              unit = "  ";
            };
          }
          # TOML
          {
            name = "toml";
            scope = "source.toml";
            injection-regex = "toml";
            file-types = [ "toml" ];
            comment-token = "#";
            language-servers = [ "taplo" ];
            indent = {
              tab-width = 2;
              unit = "  ";
            };
            auto-format = true;
          }
          # Markdown
          {
            name = "markdown";
            scope = "source.md";
            injection-regex = "md|markdown";
            file-types = [
              "md"
              "markdown"
              "PULLREQ_EDITMSG"
              "ISSUE_EDITMSG"
            ];
            formatter = {
              command = "prettier";
              args = [
                "--stdin-filepath"
                "file.md"
              ];
            };
            auto-format = false;
            indent = {
              tab-width = 2;
              unit = "  ";
            };
          }
          # Dockerfile
          {
            name = "dockerfile";
            scope = "source.dockerfile";
            file-types = [
              "Dockerfile"
              "dockerfile"
            ];
            comment-token = "#";
            indent = {
              tab-width = 2;
              unit = "  ";
            };
          }
          # Bash/Shell
          {
            name = "bash";
            scope = "source.bash";
            injection-regex = "(shell|bash|zsh|sh)";
            file-types = [
              "sh"
              "bash"
              "zsh"
              "zsh-theme"
              { glob = ".zshenv"; }
              { glob = ".zshrc"; }
              { glob = ".zprofile"; }
              { glob = ".bashrc"; }
              { glob = ".bash_profile"; }
              { glob = ".bash_login"; }
              { glob = ".profile"; }
              { glob = ".tmux.conf"; }
            ];
            shebangs = [
              "sh"
              "bash"
              "dash"
              "zsh"
            ];
            comment-token = "#";
            language-servers = [ "bash-language-server" ];
            formatter = {
              command = "shfmt";
              args = [
                "-i"
                "2"
              ];
            };
            auto-format = true;
            indent = {
              tab-width = 2;
              unit = "  ";
            };
          }
          # CSS
          {
            name = "css";
            scope = "source.css";
            file-types = [ "css" ];
            formatter = {
              command = "prettier";
              args = [
                "--stdin-filepath"
                "file.css"
              ];
            };
            auto-format = true;
            indent = {
              tab-width = 2;
              unit = "  ";
            };
          }
          # HTML
          {
            name = "html";
            scope = "text.html.basic";
            file-types = [ "html" ];
            formatter = {
              command = "prettier";
              args = [
                "--stdin-filepath"
                "file.html"
              ];
            };
            auto-format = true;
            indent = {
              tab-width = 2;
              unit = "  ";
            };
          }
          # JavaScript
          {
            name = "javascript";
            scope = "source.js";
            file-types = [
              "js"
              "mjs"
            ];
            language-servers = [ "typescript-language-server" ];
            auto-format = true;
            indent = {
              tab-width = 2;
              unit = "  ";
            };
          }
          # TypeScript
          {
            name = "typescript";
            scope = "source.ts";
            file-types = [ "ts" ];
            language-servers = [ "typescript-language-server" ];
            auto-format = true;
            indent = {
              tab-width = 2;
              unit = "  ";
            };
          }
          # TSX
          {
            name = "tsx";
            scope = "source.tsx";
            file-types = [ "tsx" ];
            language-servers = [ "typescript-language-server" ];
            auto-format = true;
            indent = {
              tab-width = 2;
              unit = "  ";
            };
          }
          # Lua
          {
            name = "lua";
            scope = "source.lua";
            file-types = [ "lua" ];
            language-servers = [ "lua-language-server" ];
            auto-format = true;
            indent = {
              tab-width = 2;
              unit = "  ";
            };
          }
          # HCL / Terraform
          {
            name = "hcl";
            scope = "source.hcl";
            language-id = "terraform";
            injection-regex = "(hcl|tf|nomad)";
            file-types = [
              "hcl"
              "tf"
              "nomad"
            ];
            comment-token = "#";
            block-comment-tokens = {
              start = "/*";
              end = "*/";
            };
            language-servers = [ "terraform-ls" ];
            auto-format = true;
            indent = {
              tab-width = 2;
              unit = "  ";
            };
          }
          # Terraform variables
          {
            name = "tfvars";
            scope = "source.tfvars";
            language-id = "terraform-vars";
            grammar = "hcl";
            file-types = [ "tfvars" ];
            comment-token = "#";
            block-comment-tokens = {
              start = "/*";
              end = "*/";
            };
            language-servers = [ "terraform-ls" ];
            auto-format = true;
            indent = {
              tab-width = 2;
              unit = "  ";
            };
          }
          # Fish
          {
            name = "fish";
            scope = "source.fish";
            file-types = [ "fish" ];
            comment-token = "#";
            language-servers = [ "fish-lsp" ];
            formatter = {
              command = "fish_indent";
            };
            auto-format = true;
            indent = {
              tab-width = 2;
              unit = "  ";
            };
          }
        ];
        language-server = {
          gopls = {
            command = "gopls";
            args = [ "serve" ];
          };
          rust-analyzer = {
            command = "rust-analyzer";
            config.check.command = "clippy";
          };
          yaml-language-server = {
            command = "yaml-language-server";
            args = [ "--stdio" ];
          };
          vscode-json-language-server = {
            command = "vscode-json-language-server";
            args = [ "--stdio" ];
          };
          taplo = {
            command = "taplo";
            args = [
              "lsp"
              "stdio"
            ];
          };
          bash-language-server = {
            command = "bash-language-server";
            args = [ "start" ];
          };
          typescript-language-server = {
            command = "typescript-language-server";
            args = [ "--stdio" ];
          };
          lua-language-server = {
            command = "lua-language-server";
          };
          terraform-ls = {
            command = "terraform-ls";
            args = [ "serve" ];
          };
          fish-lsp = {
            command = "fish-lsp";
            args = [ "start" ];
          };
        };
      };
    };

    fzf = {
      enable = true;
      enableZshIntegration = true;
    };

    # Alacritty (theme is managed by akari-theme module)
    alacritty = {
      enable = true;
      settings = {
        env.TERM = "xterm-256color";
        font = {
          builtin_box_drawing = true;
          size = fontSize;
          bold = {
            family = fontFamily;
            style = "Bold";
          };
          italic = {
            family = fontFamily;
            style = "Italic";
          };
          normal = {
            family = fontFamily;
            style = "Regular";
          };
        };
        terminal.shell = {
          program = "/bin/zsh";
          args = [
            "-l"
            "-c"
            "tmux new-session -AD -s zzz"
          ];
        };
        window = {
          decorations = "none";
          dynamic_padding = true;
          option_as_alt = "Both";
          padding = {
            x = 5;
            y = 5;
          };
        };
        cursor.style = {
          shape = "Block";
          blinking = "Off";
        };
        keyboard.bindings = [ ];
      };
    };

    # Tmux
    tmux = {
      enable = true;
      prefix = "C-t";
      keyMode = "vi";
      escapeTime = 0;
      baseIndex = 1;
      mouse = true;
      terminal = "screen-256color";
      historyLimit = 2000;

      extraConfig = ''
        # Remove session flags so new windows get fresh environment from /etc/zshenv
        set-environment -gu __HM_SESS_VARS_SOURCED
        set-environment -gu __HM_ZSH_SESS_VARS_SOURCED
        set-environment -gu __ETC_ZSHENV_SOURCED
        set-environment -gu __NIX_DARWIN_SET_ENVIRONMENT_DONE

        setenv LANG en_US.UTF-8

        # Nested tmux (F12 to toggle local tmux on/off)
        bind -T root F12 \
          set prefix None \; set key-table off \; refresh-client -S
        bind -T off F12 \
          set -u prefix \; set -u key-table \; refresh-client -S

        set-option -g default-shell /bin/zsh
        set-option -g default-command "exec arch -arch arm64 /bin/zsh --login"
        set-option -g focus-events on

        # Split window from current path
        bind-key \\ split-window -hf -c '#{pane_current_path}'
        bind-key | split-window -hfb -c '#{pane_current_path}'

        # Vertical split window from current path
        bind-key - split-window -v -c '#{pane_current_path}'
        bind-key _ split-window -vb -l 40% -c '#{pane_current_path}'

        # Rebalance pane layout
        bind-key = select-layout -E

        # New Window
        bind-key c new-window -c '#{pane_current_path}'

        # Swap & Select window in order
        bind-key ] swap-window -t +1\; select-window -t +1
        bind-key [ swap-window -t -1\; select-window -t -1

        # Move window in order
        bind-key C-l select-window -t +1
        bind-key C-h select-window -t -1

        # Custom mouse settings
        unbind-key -T root MouseDown1Pane
        unbind-key -T root MouseDown3Pane

        # Allow applications to use OSC 52 to access clipboard
        set -g set-clipboard on
        set -g allow-passthrough on

        # Window settings
        set-option -g renumber-windows on
        set-window-option -g pane-base-index 1

        # Pane selection timeout (for prefix + q)
        set -g display-panes-time 3000

        # Pane Title
        set-option -g pane-border-status top
        bind-key C-t run-shell 'status=$(tmux show-window-option -v pane-border-status); if [ "$status" = "top" ]; then tmux setw pane-border-status off; else tmux setw pane-border-status top; fi'
        bind-key : command-prompt -p "(rename-pane)" "select-pane -T %%"

        # Resize pane
        bind-key -r H resize-pane -L 5
        bind-key -r J resize-pane -D 5
        bind-key -r K resize-pane -U 5
        bind-key -r L resize-pane -R 5

        # Change active pane
        bind-key h select-pane -L
        bind-key j select-pane -D
        bind-key k select-pane -U
        bind-key l select-pane -R

        # Reload config file
        bind-key r source-file ~/.config/tmux/tmux.conf\; display-message "[tmux] config reloaded!"

        # sync
        bind a setw synchronize-panes \; display "synchronize-panes #{?pane_synchronized,on,off}"

        # Look up in a man-page
        bind-key m command-prompt -p "Man:" "split-window 'man %%'"

        # terminal overrides
        set-option -ga terminal-overrides ",xterm-256color:Tc"

        # status bar
        set-option -g status-position top

        # Clear default status-right (drops the date/time tmux ships with).
        # tpm runs after this, so tmux-continuum re-injects its save trigger.
        set-option -g status-right ""

        # Claude Code agent session status glyph in window-status.
        # @claude_agent_status is set per-window by Claude Code hooks
        # (running/waiting/attention) and unset on SessionEnd.
        # Config commands apply in order, so these set-options run after
        # akari's run-shell sourced its own format and win (verified via a
        # fresh tmux server, not just a live reload).
        # #{E:...} forces a second expansion so the nested #{?...} inside the
        # user option is evaluated. akari colors are hardcoded since its
        # %hidden palette vars are local to akari-night.conf; they match the
        # night variant, so switching @akari_variant to dawn would mismatch.
        # running shows an animated spinner driven by @claude_spinner_frame
        # (set by the claude-tmux-spinner background loop); falls back to the
        # gear glyph until the loop produces a frame.
        set-option -g @claude_agent_glyph "#{?#{==:#{@claude_agent_status},running},#[fg=colour214]#{?#{@claude_spinner_frame},#{@claude_spinner_frame},⚙} ,#{?#{==:#{@claude_agent_status},attention},#[fg=colour203]! ,#{?#{==:#{@claude_agent_status},waiting},#[fg=colour114]✓ ,}}}"
        # Both formats place the glyph after one leading pad space, so its
        # column is identical whether the window is current or not (the glyph
        # must not shift horizontally when you select the window). On the
        # current window the glyph also sits inside the active-bg block so the
        # highlight reads as one block instead of leaving the glyph hanging in
        # the default bg.
        set-option -g window-status-format "#[fg=#9BABB9] #{E:@claude_agent_glyph}#[fg=#9BABB9]#I:#W "
        set-option -g window-status-current-format "#[bg=#3A3E40,bold] #{E:@claude_agent_glyph}#[fg=#E26A3B]#I:#W #[bg=#25231F,nobold]"

        # prefix+w (choose-tree) reuses the same agent glyph in the window
        # picker. choose-tree ignores window-status-format, so it needs an
        # explicit -F; the window-row branch (#{?window_format,...}) injects
        # #{E:@claude_agent_glyph}, which expands per-window just like the
        # status line. The rest mirrors tmux's default tree layout (name,
        # flags, pane/client counts, session summary). Caveat: the spinner
        # does not animate live here (choose-tree renders a snapshot), but the
        # static glyphs (frozen running frame / ✓ / ! / gear) and colors show.
        bind-key w choose-tree -Zw -F "#{?pane_format,#{pane_current_command},#{?window_format,#{E:@claude_agent_glyph}#{window_name}#{window_flags}#{?#{==:#{window_panes},1},, (#{window_panes} panes)}#{?window_active_clients, (#{window_active_clients} clients),},#{session_windows} windows#{?session_attached, (attached),}}}"

        # Animate the running glyph: a background loop advances
        # @claude_spinner_frame while any window is running. Bound to this tmux
        # server via run-shell -b; single-instance via @claude_spinner_pid.
        run-shell -b "~/.config/scripts/claude-tmux-spinner.sh"

        # vi mode
        set -g status-keys vi

        bind-key v copy-mode \; display "Copy mode!"

        bind-key p run-shell -b "~/.config/tmux/plugins/tmux-fzf/scripts/clipboard.sh buffer"

        bind-key -T edit-mode-vi Up send-keys -X history-up
        bind-key -T edit-mode-vi Down send-keys -X history-down
        unbind-key -T copy-mode-vi Space

        bind-key -T copy-mode-vi v send-keys -X begin-selection
        bind-key -T copy-mode-vi V send-keys -X select-line
        bind-key -T copy-mode-vi C-v send-keys -X rectangle-toggle
        bind-key -T copy-mode-vi c send-keys -X clear-selection
        bind-key -T copy-mode-vi H send-keys -X start-of-line
        bind-key -T copy-mode-vi L send-keys -X end-of-line
        bind-key -T copy-mode-vi Enter send-keys -X copy-pipe-and-cancel "pbcopy"
        bind-key -T copy-mode-vi y send-keys -X copy-pipe-and-cancel "pbcopy"
        bind-key -T copy-mode-vi MouseDragEnd1Pane send-keys -X copy-pipe-and-cancel "pbcopy"

        TMUX_FZF_SED="/usr/local/opt/gnu-sed/libexec/gnubin/sed"

        # List of plugins
        set -g @plugin 'tmux-plugins/tpm'
        set -g @plugin 'tmux-plugins/tmux-open'
        set -g @plugin 'sainnhe/tmux-fzf'
        set -g @plugin 'tmux-plugins/tmux-resurrect'
        set -g @resurrect-capture-pane-contents 'on'
        set -g @plugin 'tmux-plugins/tmux-continuum'
        set -g @continuum-restore 'on'
        set -g @continuum-save-interval '10'
        # akari-tmux is now managed by akari-theme module
        set -g @plugin 'cappyzawa/tmux-popups'
        set -g @popup_l 'gh cd -p 1'
        set -g @popup_c 'gh cd -p 1 -c claude'
        set -g @popup_f 'hx .'

        # Initialize TMUX plugin manager (keep this line at the very bottom)
        run -b '~/.config/tmux/plugins/tpm/tpm'
      '';
    };

    # Zsh
    zsh = {
      enable = true;
      dotDir = "${config.xdg.configHome}/zsh";
      autosuggestion.enable = true;
      syntaxHighlighting.enable = true;
      defaultKeymap = "viins"; # Start in vi insert mode

      history = {
        size = 50000;
        save = 50000;
        path = "${config.home.homeDirectory}/.zsh_history";
        extended = true;
        ignoreDups = true;
        ignoreAllDups = true;
        ignoreSpace = true;
        expireDuplicatesFirst = true;
        share = true;
      };

      plugins = [
        # zsh-defer for deferred loading
        {
          name = "zsh-defer";
          src = pkgs.fetchFromGitHub {
            owner = "romkatv";
            repo = "zsh-defer";
            rev = "53a26e287fbbe2dcebb3aa1801546c6de32416fa";
            sha256 = "sha256-MFlvAnPCknSgkW3RFA8pfxMZZS/JbyF3aMsJj9uHHVU=";
          };
        }
        # fzf-tab for tab completion with fzf
        {
          name = "fzf-tab";
          src = pkgs.fetchFromGitHub {
            owner = "Aloxaf";
            repo = "fzf-tab";
            rev = "v1.2.0";
            sha256 = "sha256-q26XVS/LcyZPRqDNwKKA9exgBByE0muyuNb0Bbar2lY=";
          };
        }
        # akari-fzf and akari-zsh are now managed by akari-theme module
      ];

      initContent = ''
        # Deduplicate PATH entries
        typeset -U path

        # Direnv (deferred)
        zsh-defer eval "$(direnv hook zsh)"

        # Source local config files
        for config_file ("''${XDG_CONFIG_HOME:-$HOME/.config}"/zsh/*.zsh(N)); do
          source "$config_file"
        done

        # Deferred config files
        for config_file ("''${XDG_CONFIG_HOME:-$HOME/.config}"/zsh/*.defer.zsh(N)); do
          zsh-defer source "$config_file"
        done

        # Load local configuration (machine-specific, secrets)
        [[ -f ~/.zshrc.local ]] && source ~/.zshrc.local
      '';

      # Zsh options and environment variables
      # LG_CONFIG_FILE is managed by akari-theme module
      sessionVariables = {
        KEYTIMEOUT = "20";
        EDITOR = "hx";
        VISUAL = "hx";
        CVSEDITOR = "hx";
        SVN_EDITOR = "hx";
        GIT_EDITOR = "hx";
        GEM_HOME = "$HOME/.gem/ruby";
      };

      shellAliases = {
        # Navigation
        ".." = "cd ..";
        l = "ls -l";
        ll = "ls -lF";
        lla = "ls -lAF";
        la = "ls -AF";
        lx = "ls -lXB";
        lk = "ls -lSr";
        lc = "ls -ltcr";
        lu = "ls -ltur";
        lt = "ls -ltr";
        lr = "ls -lR";

        # System utilities
        du = "du -h";
        job = "jobs -l";
        grep = "grep --color=auto";
        fgrep = "fgrep --color=auto";
        egrep = "egrep --color=auto";

        # macOS specific
        flushdns = "sudo killall -HUP mDNSResponder";

        # Git
        gst = "git status";

        # Kubernetes
        k = "kubectl";

        # Colima profiles (aarch64 and amd64)
        colima-aarch64-start = "colima start docker-build-aarch64 --save-config=false";
        colima-aarch64-stop = "colima stop docker-build-aarch64";
        colima-aarch64-status = "colima status docker-build-aarch64";

        colima-amd64-start = "colima start --profile docker-build-amd64 --arch x86_64 --cpu 4 --memory 8 --vm-type vz --save-config=false";
        colima-amd64-stop = "colima stop docker-build-amd64";
        colima-amd64-status = "colima status docker-build-amd64";

        # Tools (Nix-managed, always available)
        ls = "eza";
        vim = "hx";
      };
    };
  };

  launchd.agents.hammerspoon = {
    enable = true;
    config = {
      ProgramArguments = [
        "/usr/bin/open"
        "-g"
        "-a"
        "/Applications/Hammerspoon.app"
      ];
      RunAtLoad = true;
      ProcessType = "Interactive";
    };
  };

  xdg = {
    # XDG Base Directory
    enable = true;

    # Config files
    configFile = {
      # AeroSpace is managed by programs.aerospace

      # Git allowed signers (for `git log --show-signature` verification)
      "git/allowed_signers".source = ../../config/git/allowed_signers;

      # JankyBorders
      "borders/bordersrc" = {
        source = ../../config/borders/bordersrc;
        executable = true;
      };

      # SketchyBar
      "sketchybar/sketchybarrc" = {
        source = ../../config/sketchybar/sketchybarrc;
        executable = true;
      };
      "sketchybar/init.lua".source = ../../config/sketchybar/init.lua;
      "sketchybar/bar.lua".source = ../../config/sketchybar/bar.lua;
      "sketchybar/colors.lua".source = ../../config/sketchybar/colors.lua;
      "sketchybar/default.lua".source = ../../config/sketchybar/default.lua;
      "sketchybar/icons.lua".source = ../../config/sketchybar/icons.lua;
      "sketchybar/settings.lua".source = ../../config/sketchybar/settings.lua;
      "sketchybar/helpers/init.lua".source = ../../config/sketchybar/helpers/init.lua;
      "sketchybar/helpers/default_font.lua".source = ../../config/sketchybar/helpers/default_font.lua;
      "sketchybar/helpers/icon_map.lua".source = ../../config/sketchybar/helpers/icon_map.lua;
      "sketchybar/items/init.lua".source = ../../config/sketchybar/items/init.lua;
      "sketchybar/items/spaces.lua".source = ../../config/sketchybar/items/spaces.lua;
      "sketchybar/items/front_app.lua".source = ../../config/sketchybar/items/front_app.lua;
      "sketchybar/items/clock.lua".source = ../../config/sketchybar/items/clock.lua;
      "sketchybar/items/date.lua".source = ../../config/sketchybar/items/date.lua;
      "sketchybar/items/media.lua".source = ../../config/sketchybar/items/media.lua;
      "sketchybar/items/widgets/init.lua".source = ../../config/sketchybar/items/widgets/init.lua;
      "sketchybar/items/widgets/battery.lua".source = ../../config/sketchybar/items/widgets/battery.lua;
      "sketchybar/items/widgets/volume.lua".source = ../../config/sketchybar/items/widgets/volume.lua;
      "sketchybar/items/widgets/cpu.lua".source = ../../config/sketchybar/items/widgets/cpu.lua;
      "sketchybar/items/widgets/memory.lua".source = ../../config/sketchybar/items/widgets/memory.lua;
      "sketchybar/items/widgets/wifi.lua".source = ../../config/sketchybar/items/widgets/wifi.lua;

      # Alacritty is managed by programs.alacritty + akari-theme module

      # Rex (linked to the checkout, not the store, so `rex config reload` picks
      # up edits without a switch)
      "rex/init.lua".source =
        config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/ghq/src/github.com/cappyzawa/nix-config/config/rex/init.lua";
      "rex/rex-workspaces".source = "${rex-workspaces-pkg}/share/rex-workspaces/lua/rex-workspaces";

      # Helix is managed by programs.helix + akari-theme module

      # pnpm global config (supply-chain hardening via release cooldown)
      "pnpm/rc".text = ''
        minimumReleaseAge=10080
      '';

      # Zsh config files
      "zsh/10_aliases.zsh".source = ../../config/zsh/10_aliases.zsh;
      "zsh/20_keybinds.zsh".source = ../../config/zsh/20_keybinds.zsh;
      "zsh/30_fzf.zsh".source = ../../config/zsh/30_fzf.zsh;
      "zsh/40_integrations.zsh".source = ../../config/zsh/40_integrations.zsh;

      # Bat theme is managed by akari-theme module

      # Karabiner-Elements (force to avoid .backup conflict with Karabiner's own backup)
      "karabiner/karabiner.json" = {
        source = ../../config/karabiner/karabiner.json;
        force = true;
      };

      # TPM (Tmux Plugin Manager)
      "tmux/plugins/tpm" = {
        source = tpm;
        recursive = true;
      };

      # Scripts
      "scripts/set-wallpaper.py" = {
        source = ../../config/scripts/set-wallpaper.py;
        executable = true;
      };
      "scripts/claude-tmux-spinner.sh" = {
        source = ../../config/scripts/claude-tmux-spinner.sh;
        executable = true;
      };
    };
  };

}
