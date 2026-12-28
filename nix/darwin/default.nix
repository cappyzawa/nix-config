{
  config,
  pkgs,
  lib,
  inputs,
  configName,
  currentUser,
  username,
  ...
}:

let
  brewUser = config.homebrew.user; # = system.primaryUser
  brewUserHome = lib.attrByPath [ brewUser "home" ] "/Users/${brewUser}" config.users.users;

  # Homebrew 6.0 requires non-official taps to be trusted before their
  # formulae/casks load. Trust every third-party tap this config references:
  # explicitly declared taps plus the tap prefix of any fully-qualified
  # ("user/repo/name") brew or cask. Custom-remote taps (clone_target) match by
  # remote URL rather than "user/repo", so they are rejected by an assertion
  # below instead of being silently mis-seeded here.
  tapOfQualifiedPackage =
    name:
    let
      parts = lib.splitString "/" name;
    in
    lib.optionalString (
      builtins.length parts >= 3
    ) "${builtins.elemAt parts 0}/${builtins.elemAt parts 1}";
  packageTaps = builtins.filter (s: s != "") (
    map (p: tapOfQualifiedPackage p.name) (config.homebrew.brews ++ config.homebrew.casks)
  );
  declaredTaps = map (t: t.name) config.homebrew.taps;
  trustedTaps = lib.unique (map lib.toLower (declaredTaps ++ packageTaps));

  homebrewTrust = (pkgs.formats.json { }).generate "homebrew-trust.json" {
    trustedtaps = trustedTaps;
  };
  homebrewBrewfile = pkgs.writeText "Brewfile" config.homebrew.brewfile;

  screenshotDir = "${config.users.users.${username}.home}/Pictures/Screenshots";
in
{
  imports = [
    ../modules/shared.nix
  ];

  config = {
    home-manager.users.${username}.shared.mainApp = config.shared.mainApp;

    system = {
      # Primary user for user-specific settings
      primaryUser = username;

      # System state version
      stateVersion = 6;

      startup.chime = false;

      # macOS system settings
      defaults = {
        # Dock
        dock = {
          autohide = true;
          minimize-to-application = true;
          mineffect = "scale";
          show-recents = false;
          tilesize = 48;
          # AeroSpace parks windows off-screen; grouping keeps Mission Control readable
          expose-group-apps = true;
          persistent-apps = [
            config.shared.mainApp.path
            "/Applications/Google Chrome.app"
          ];
        };

        # Finder
        finder = {
          AppleShowAllExtensions = true;
          ShowPathbar = true;
          FXEnableExtensionChangeWarning = false;
          FXPreferredViewStyle = "Nlsv"; # List view
          FXDefaultSearchScope = "SCcf"; # Search the current folder
          _FXSortFoldersFirst = true;
          NewWindowTarget = "Home";
          ShowStatusBar = true;
          FXRemoveOldTrashItems = true; # Empty items older than 30 days
        };

        # AeroSpace recommends one Space across displays to avoid focus bugs (needs logout)
        spaces.spans-displays = true;

        # Screenshots
        screencapture = {
          location = screenshotDir;
          disable-shadow = true;
        };

        # Leave the fn (globe) key unused; Karabiner handles input source switching
        hitoolbox.AppleFnUsageType = "Do Nothing";

        # Trackpad
        trackpad = {
          Clicking = true;
          TrackpadRightClick = true;
        };

        # Mouse
        ".GlobalPreferences"."com.apple.mouse.scaling" = 1.5;

        # Global settings
        NSGlobalDomain = {
          ApplePressAndHoldEnabled = false; # Enable key repeat instead of accent menu
          AppleShowAllExtensions = true;
          InitialKeyRepeat = 15;
          KeyRepeat = 2;
          _HIHideMenuBar = true; # Hide menu bar for sketchybar
          AppleInterfaceStyle = "Dark";
          NSAutomaticCapitalizationEnabled = false;
          NSAutomaticPeriodSubstitutionEnabled = false;
          NSAutomaticSpellingCorrectionEnabled = false;
          NSDocumentSaveNewDocumentsToCloud = false;
          NSWindowShouldDragOnGesture = true; # Ctrl+Cmd drag moves windows from anywhere
          NSNavPanelExpandedStateForSaveMode = true;
          AppleKeyboardUIMode = 3; # Tab moves focus to every control
        };

        # Window Manager (disable desktop widgets and built-in tiling that fights AeroSpace)
        WindowManager = {
          EnableStandardClickToShowDesktop = false;
          StandardHideWidgets = true;
          EnableTilingByEdgeDrag = false;
          EnableTopTilingByEdgeDrag = false;
          EnableTilingOptionAccelerator = false;
        };

        # Keyboard shortcuts
        CustomUserPreferences = {
          # Disable App Nap for Slack so huddle audio does not drop out when its
          # window is moved off-screen by AeroSpace on inactive workspaces.
          "com.tinyspeck.slackmacgap" = {
            NSAppSleepDisabled = true;
          };
          "com.apple.desktopservices" = {
            DSDontWriteNetworkStores = true;
            DSDontWriteUSBStores = true;
          };
          # The whole array is replaced, so the palette entries macOS enables by
          # default must be listed too or the emoji/50-on palettes disappear.
          "com.apple.HIToolbox" = {
            AppleEnabledInputSources = [
              {
                InputSourceKind = "Keyboard Layout";
                "KeyboardLayout ID" = 252;
                "KeyboardLayout Name" = "ABC";
              }
              {
                "Bundle ID" = "com.apple.inputmethod.Kotoeri.RomajiTyping";
                "Input Mode" = "com.apple.inputmethod.Japanese";
                InputSourceKind = "Input Mode";
              }
              {
                "Bundle ID" = "com.apple.inputmethod.Kotoeri.RomajiTyping";
                InputSourceKind = "Keyboard Input Method";
              }
              {
                "Bundle ID" = "com.apple.CharacterPaletteIM";
                InputSourceKind = "Non Keyboard Input Method";
              }
              {
                "Bundle ID" = "com.apple.50onPaletteIM";
                InputSourceKind = "Non Keyboard Input Method";
              }
            ];
          };
          "com.apple.symbolichotkeys" = {
            AppleSymbolicHotKeys = {
              # Disable Spotlight search (Command + Space)
              "64" = {
                enabled = false;
              };
              # Show Notification Center: Command + Option + N
              "163" = {
                enabled = true;
                value = {
                  parameters = [
                    110 # 'n' ASCII code
                    45 # N key code
                    1572864 # Command (1048576) + Option (524288)
                  ];
                  type = "standard";
                };
              };
            };
          };
        };
      };

      activationScripts = {
        # Seed Homebrew's tap trust store before `brew bundle` runs (the homebrew
        # activation step runs after preActivation). brew aborts the whole
        # activation on an untrusted tap, so the file must already exist.
        preActivation.text = lib.mkBefore (
          lib.optionalString config.homebrew.enable ''
            /usr/bin/install -d -o ${lib.escapeShellArg brewUser} -m 0755 ${lib.escapeShellArg "${brewUserHome}/.config/homebrew"}
            /usr/bin/install -o ${lib.escapeShellArg brewUser} -m 0600 ${lib.escapeShellArg "${homebrewTrust}"} ${lib.escapeShellArg "${brewUserHome}/.config/homebrew/trust.json"}
          ''
        );

        # Set desktop wallpaper to akari-night background color
        extraActivation.text = ''
          sudo -u ${username} mkdir -p ${lib.escapeShellArg screenshotDir}
          sudo -u ${username} /usr/bin/python3 /Users/${username}/.config/scripts/set-wallpaper.py || true
        '';

        # Apply settings without logout/login
        postActivation.text = ''
          sudo -u ${username} /System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings -u

          # Homebrew 6.0 enables every cleanup extension during bundle install;
          # run cleanup separately to preserve non-declared MAS apps.
          if [ -f "/opt/homebrew/bin/brew" ]; then
            PATH="/opt/homebrew/bin:${pkgs.mas}/bin:$PATH" sudo --preserve-env=PATH --user=${lib.escapeShellArg brewUser} --set-home env HOMEBREW_NO_UPGRADE_AUTO_UPDATES_CASKS=1 XDG_CONFIG_HOME=${lib.escapeShellArg "${brewUserHome}/.config"} brew bundle cleanup --file=${lib.escapeShellArg homebrewBrewfile} --force --zap --no-mas
          fi
        '';
      };
    };

    # Treat the Mac as a desktop while it is on AC power. A KVM input switch drops
    # the display link for under a second, which is enough for powerd to put a
    # closed-lid Mac into clamshell sleep, and no assertion third-party code can
    # take prevents that; disablesleep does, but it is system-wide rather than
    # per power source, so this daemon follows the power source instead.
    launchd.daemons.sleep-on-battery-only.serviceConfig = {
      ProgramArguments = [
        "/bin/sh"
        "${../../config/sleep-on-battery-only/sleep-on-battery-only.sh}"
      ];
      RunAtLoad = true;
      StartInterval = 10;
      StandardOutPath = "/var/log/sleep-on-battery-only.log";
      StandardErrorPath = "/var/log/sleep-on-battery-only.log";
    };

    # Stands in for nix.gc.automatic, which requires nix.enable. determinate-nixd
    # collects only when it decides space is needed, so paths freed by pruning
    # generations would otherwise stay in the store until then.
    launchd.daemons.collect-garbage.serviceConfig = {
      ProgramArguments = [
        "/nix/var/nix/profiles/default/bin/nix-collect-garbage"
        "--delete-older-than"
        "14d"
      ];
      StartCalendarInterval = [
        {
          Weekday = 0;
          Hour = 12;
          Minute = 0;
        }
      ];
      StandardOutPath = "/var/log/collect-garbage.log";
      StandardErrorPath = "/var/log/collect-garbage.log";
    };

    # Disable nix-darwin's Nix management (using Determinate Nix)
    nix.enable = false;

    # Add Determinate Nix and Homebrew to PATH
    environment.systemPath = [
      "/nix/var/nix/profiles/default/bin"
      "/opt/homebrew/bin"
    ];

    nixpkgs = {
      # Allow unfree packages
      config.allowUnfree = true;

      # The platform the configuration will be used on
      hostPlatform = "aarch64-darwin";

      overlays = [
        (_final: prev: {
          # krunkit only serves Colima's krunkit VM type, but it pulls in the
          # gfxstream source build, which breaks on Darwin. Our profiles use vz.
          colima = prev.colima.override { krunkit = null; };
        })
      ];
    };

    # User configuration
    users.users.${username} = {
      name = username;
      home = "/Users/${username}";
    };

    # The tap trust seeding above keys on "user/repo"; custom-remote taps are
    # matched by their clone URL instead, so fail loudly rather than seed a
    # reference that Homebrew would never match.
    assertions = [
      {
        assertion = lib.all (tap: tap.clone_target == null) config.homebrew.taps;
        message = "Homebrew tap trust seeding does not support taps with clone_target.";
      }
    ];

    # Homebrew configuration
    homebrew = {
      enable = true;

      onActivation = {
        autoUpdate = true;
        upgrade = true;
        cleanup = "none";
        extraEnv = {
          # Pin the trust store location so `brew bundle` reads the same
          # trust.json that preActivation seeds (activation runs without
          # XDG_CONFIG_HOME, so brew would otherwise fall back to ~/.homebrew).
          XDG_CONFIG_HOME = "${brewUserHome}/.config";
          # Homebrew 6.0 defaults HOMEBREW_UPGRADE_AUTO_UPDATES_CASKS to true, so
          # `brew upgrade` now targets `auto_updates true` casks whenever the app
          # bundle version differs from the tap version. Self-updating apps trail
          # the tap during staged rollouts (Chrome via Keystone), so activation
          # would re-download the cask and force-quit the running app, only to be
          # overwritten by the app's own updater. Restore the pre-6.0 behaviour and
          # let those casks update themselves; `brew upgrade --cask --greedy` still
          # works for one-off manual upgrades. Homebrew treats any non-empty value
          # as "set", so this can only be disabled by removing the line.
          HOMEBREW_NO_UPGRADE_AUTO_UPDATES_CASKS = "1";
        };
      };

      taps = [
        "FelixKratz/formulae"
        "k1LoW/tap"
        "hashicorp/tap"
      ];

      brews = [
        "ffmpeg"
        "lua"
        "mas"
        "switchaudio-osx"
        "nowplaying-cli"
        "terminal-notifier"
        "FelixKratz/formulae/borders"
        "FelixKratz/formulae/sketchybar"
        "k1LoW/tap/mo"
        "agent-browser"
        "oven-sh/bun/bun"
        "typst"
        "marp-cli"
        "terraform-ls" # Terraform language server
        "quint" # Quint specification CLI
        "hashicorp/tap/terraform" # Terraform (BSL: prebuilt binary instead of slow Nix source build)
      ];

      casks = [
        "1password"
        "raycast"
        "rex-app"
        "claude"
        # Codex is shipped inside the ChatGPT app; the standalone `codex-app`
        # cask is discontinued upstream and gets disabled on 2027-07-12.
        "chatgpt"
        "google-chrome"
        "hammerspoon"
        "karabiner-elements"
        "font-moralerspace"
        "sf-symbols"
        "font-sf-mono"
        "font-sf-pro"
        "font-sketchybar-app-font"
        "obsidian"
        "dropbox"
        "appcleaner"
        "logi-options+"
        "ddpm"
      ];

      masApps = {
        "Kindle" = 302584613;
      };
    };

    # Enable Touch ID for sudo
    security.pam.services.sudo_local.touchIdAuth = true;
  };
}
