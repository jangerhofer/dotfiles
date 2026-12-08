{
  description = "Cross-platform development environment";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    rex = {
      url = "https://pkgs.superlogical.com/rex/nix/stable.tar.gz";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    home-manager = {
      url = "github:nix-community/home-manager/release-26.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nix-darwin = {
      url = "github:nix-darwin/nix-darwin/nix-darwin-26.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      nixpkgs-unstable,
      rex,
      home-manager,
      nix-darwin,
    }:
    let
      homebrewPackages = import ./data/homebrew-packages.nix;
      darwinFontPackages = pkgs: [
        pkgs.nerd-fonts.inconsolata
        pkgs.nerd-fonts.jetbrains-mono
        pkgs.nerd-fonts.symbols-only
      ];
      mkDarwinConfig =
        username:
        nix-darwin.lib.darwinSystem {
          system = "aarch64-darwin";
          specialArgs = { inherit username; };
          modules = [
            (
              { pkgs, ... }:
              {
                # Required nix-darwin settings
                system.stateVersion = 6;
                system.primaryUser = username;
                nix.enable = false;
                system.tools.darwin-option.enable = false;

                # macOS system preferences
                system.defaults = {
                  NSGlobalDomain = {
                    _HIHideMenuBar = false;
                    InitialKeyRepeat = 15;
                    KeyRepeat = 2;
                    AppleShowAllExtensions = true;
                    AppleInterfaceStyle = "Dark";
                    # Disable automatic text corrections
                    NSAutomaticCapitalizationEnabled = false;
                    NSAutomaticDashSubstitutionEnabled = false;
                    NSAutomaticPeriodSubstitutionEnabled = false;
                    NSAutomaticQuoteSubstitutionEnabled = false;
                    NSAutomaticSpellingCorrectionEnabled = false;
                    # Enable full keyboard access for all controls
                    AppleKeyboardUIMode = 3;
                    # Disable press-and-hold for keys in favor of key repeat
                    ApplePressAndHoldEnabled = false;
                  };

                  dock = {
                    autohide = true;
                    show-recents = false;
                    tilesize = 16; # Minimum dock size
                    mru-spaces = false; # Don't rearrange spaces based on most recent use
                  };

                  finder = {
                    AppleShowAllFiles = true;
                    CreateDesktop = false; # Hide desktop icons
                    FXDefaultSearchScope = "SCcf"; # Search current folder by default
                    ShowPathbar = true;
                    ShowStatusBar = true;
                  };

                  trackpad = {
                    Clicking = true; # Tap to click
                    TrackpadRightClick = true;
                  };

                  screencapture = {
                    location = "~/Desktop/Screenshots";
                    type = "png";
                  };
                };

                # Custom preferences that nix-darwin doesn't support natively
                system.defaults.CustomUserPreferences = {
                  "com.apple.menuextra.clock" = {
                    ShowSeconds = true;
                  };
                  "com.apple.SoftwareUpdate" = {
                    ScheduleFrequency = 1;
                  };
                  "com.apple.screencapture" = {
                    "include-date" = false;
                  };
                };

                # Apply settings immediately and create directories
                system.activationScripts.extraActivation.text = ''
                  /System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings -u
                  sudo -u ${username} mkdir -p /Users/${username}/Desktop/Screenshots
                '';

                # Set default shell to nushell
                users.users.${username} = {
                  home = "/Users/${username}";
                  shell = pkgs.nushell;
                };

                # SSH runs commands without interactive shell startup. Rex needs
                # the Homebrew bin directory on that PATH.
                environment.etc."ssh/sshd_config.d/110-homebrew-path.conf".text = ''
                  Match User ${username}
                    SetEnv PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin
                '';

                # Add nushell to system shells
                environment.shells = with pkgs; [
                  nushell
                  bash
                  zsh
                ];

                # Install fonts system-wide into /Library/Fonts/Nix Fonts.
                fonts.packages = darwinFontPackages pkgs;

                # macOS-specific packages via Homebrew
                homebrew = {
                  enable = true;
                  taps = homebrewPackages.taps;
                  brews = homebrewPackages.brews;
                  casks = homebrewPackages.casks;
                  onActivation.cleanup = "uninstall";
                };
              }
            )
          ];
        };

      mkHomeConfig =
        {
          username,
          system,
          enableMediaServer ? false,
          homeManagerProfileName ? null,
          extraProfileModules ? [ ],
        }:
        let
          homeManagerTarget =
            if homeManagerProfileName != null then
              homeManagerProfileName
            else if enableMediaServer then
              "media-server"
            else if system == "aarch64-darwin" then
              "macos-aarch64"
            else if system == "x86_64-linux" then
              "linux-x86_64"
            else if system == "aarch64-linux" then
              "linux-aarch64"
            else
              "macos-aarch64";
          pkgs = nixpkgs.legacyPackages.${system};
          pkgsUnstable = nixpkgs-unstable.legacyPackages.${system};
        in
        home-manager.lib.homeManagerConfiguration {
          inherit pkgs;
          modules = [
            ./modules/home.nix
          ]
          ++ nixpkgs.lib.optionals pkgs.stdenv.hostPlatform.isLinux [
            rex.homeManagerModules.default
            (
              { config, ... }:
              {
                services.rex.enable = true;
                # Rex also looks here when non-interactive SSH omits the Nix profile from PATH.
                home.file.".local/bin/rex".source = "${config.programs.rex.package}/bin/rex";
              }
            )
          ]
          ++ extraProfileModules;
          extraSpecialArgs = {
            inherit username enableMediaServer pkgsUnstable;
            homeManagerProfileName = homeManagerTarget;
          };
        };
    in
    {
      # Functions to create configurations
      lib.mkDarwinConfig = mkDarwinConfig;
      lib.mkHomeConfig = mkHomeConfig;

      # Default configurations for convenience
      darwinConfigurations.default = mkDarwinConfig "jdangerhofer";

      homeConfigurations = {
        "macos-aarch64" = mkHomeConfig {
          username = "jdangerhofer";
          system = "aarch64-darwin";
        };
        "media-server" = mkHomeConfig {
          username = "jdangerhofer";
          system = "aarch64-darwin";
          enableMediaServer = true;
        };
        "macos-aarch64-rhythm" = mkHomeConfig {
          username = "jdangerhofer";
          system = "aarch64-darwin";
          homeManagerProfileName = "macos-aarch64-rhythm";
          extraProfileModules = [ ./modules/rhythm.nix ];
        };
        "linux-x86_64" = mkHomeConfig {
          username = "jdangerhofer";
          system = "x86_64-linux";
        };
        "linux-aarch64" = mkHomeConfig {
          username = "jdangerhofer";
          system = "aarch64-linux";
        };
        "vps-aarch64" = mkHomeConfig {
          username = "jda";
          system = "aarch64-linux";
          homeManagerProfileName = "vps-aarch64";
        };
      };
    };
}
