{
  config,
  pkgs,
  lib,
  homeManagerProfileName ? "macos-aarch64",
  sharedPathEntries ? [ ],
  ...
}:

let
  homeManagerTarget = homeManagerProfileName;
  homeManagerBin = "${config.home.homeDirectory}/.nix-profile/bin/home-manager";
  darwinRebuildBin = "/run/current-system/sw/bin/darwin-rebuild";
  bashBin = "${pkgs.bash}/bin/bash";
  nixBinDir = "/nix/var/nix/profiles/default/bin";
in
{
  programs.nushell = {
    enable = true;

    # Environment variables
    environmentVariables = {
      EDITOR = "hx";
      VISUAL = "hx";
      SSL_CERT_FILE = "${config.home.sessionVariables.SSL_CERT_FILE}";
      SSL_CERT_DIR = "${config.home.sessionVariables.SSL_CERT_DIR}";
      NODE_EXTRA_CA_CERTS = "${config.home.sessionVariables.NODE_EXTRA_CA_CERTS}";
      NIX_SSL_CERT_FILE = "${config.home.sessionVariables.NIX_SSL_CERT_FILE}";
      CURL_CA_BUNDLE = "${config.home.sessionVariables.CURL_CA_BUNDLE}";
    };

    # Shell aliases
    shellAliases = {
      b = "brew";
      k = "kubectl";
      d = "lazydocker";
      lg = "lazygit";
      yt = "yt-dlp";
      zj = "zellij";
      zls = "zellij list-sessions";
      za = "zellij attach";
      zc = "zellij attach --create";
      zbg = "zellij attach --create-background";
      zk = "zellij kill-session";
      l = "eza -la";
      claude = "/Users/jdangerhofer/.claude/local/claude";

      # History management (Nushell doesn't have history merge - it auto-syncs)
      # hsync = "history merge";  # Not needed in Nushell

      # Nix aliases
      nb = "nix build";
      nd = "nix develop";
      nf = "nix flake";
      ns = "nix shell";
      nr = "nix run";
      nfc = "nix flake check";
      nfu = "nix flake update";
      nt = "nix-tree";

      # Nix update workflow aliases
      nroll = "${homeManagerBin} generations";
      nnews = "${homeManagerBin} news --flake ~/.config/nix#${homeManagerTarget}";

      # Expire old Home Manager generations by timestamp, e.g. hmgc '-30 days'
      hmgc = "${homeManagerBin} expire-generations";

      # Delete old profile generations, then garbage-collect unreachable store paths
      ngc = "nix-collect-garbage -d";

      # Delete profile generations older than a given age, e.g. ngco 30d
      ngco = "nix-collect-garbage --delete-older-than";

      # Garbage-collect unreachable store paths without touching profile generations
      nsgc = "nix store gc";

      # Deduplicate identical files in the Nix store to recover disk space
      nopt = "nix store optimise";
      # System-wide generation cleanup; useful when root-owned profiles are involved
      dgc = "sudo nix-collect-garbage -d";

      # macOS open utility
      f = "/usr/bin/open";

    };

    # Nushell configuration
    extraConfig = ''
      # Load completions with proper paths
      use ~/.config/nushell/completions/git-completions.nu *
      use ${pkgs.nu_scripts}/share/nu_scripts/custom-completions/nix/nix-completions.nu *

      def complete-git-subcommands-and-aliases [] {
        let subcommands = (
          ^git help -a
          | lines
          | where {|line| $line | str starts-with "   "}
          | parse -r '\s*(?P<value>[^ ]+)\s*(?P<description>\w.*)?'
          | get value
        )
        let aliases = (complete-git-aliases)
        $subcommands | append $aliases | uniq | sort
      }

      def complete-git-alias-map [] {
        let raw = (^git config --get-regexp '^alias\.' | complete)
        if $raw.exit_code != 0 {
          return []
        }
        $raw.stdout
        | lines
        | parse -r '^alias\.(?P<name>\S+)\s+(?P<expansion>.+)$'
      }

      def complete-git-aliases [] {
        complete-git-alias-map | get -o name | default []
      }

      def resolve-git-command [subcommand: string] {
        let alias_match = (complete-git-alias-map | where name == $subcommand | get -o 0)
        if $alias_match == null {
          return $subcommand
        }

        let expansion = ($alias_match.expansion | str trim)
        if ($expansion | str starts-with "!") {
          return $subcommand
        }

        let words = ($expansion | split row " " | where {|word| $word != ""})
        if (($words | length) == 0) {
          return $subcommand
        }

        if $words.0 == "git" {
          return ($words.1? | default $subcommand)
        }

        $words.0
      }

      def complete-git-branches [] {
        let raw = (^git for-each-ref --format='%(refname:short)' refs/heads refs/remotes | complete)
        if $raw.exit_code != 0 {
          return []
        }
        $raw.stdout
        | lines
        | where {|branch| ($branch | str trim) != "" and (not ($branch | str ends-with "/HEAD"))}
        | uniq
        | sort
      }

      def complete-git-tags [] {
        let raw = (^git tag --list | complete)
        if $raw.exit_code != 0 {
          return []
        }
        $raw.stdout | lines | where {|tag| ($tag | str trim) != ""} | uniq | sort
      }

      def complete-git-remotes [] {
        let raw = (^git remote | complete)
        if $raw.exit_code != 0 {
          return []
        }
        $raw.stdout | lines | where {|remote| ($remote | str trim) != ""} | uniq | sort
      }

      def complete-git-files [] {
        let raw = (^git ls-files --cached --others --exclude-standard | complete)
        if $raw.exit_code != 0 {
          return []
        }
        $raw.stdout | lines | where {|file| ($file | str trim) != ""} | uniq | sort
      }

      def complete-git-args [context: string, position?: int] {
        let pos = ($position | default ($context | str length))
        let before = ($context | str substring ..$pos)
        let trailing_space = ($before | str ends-with " ")
        let tokens = ($before | str trim | split row " " | where {|tok| $tok != ""})

        let commands = (complete-git-subcommands-and-aliases)

        if (($tokens | length) <= 1) {
          return $commands
        }
        if (($tokens | length) == 2 and (not $trailing_space)) {
          return $commands
        }

        let entered_subcommand = $tokens.1
        let resolved_subcommand = (resolve-git-command $entered_subcommand)
        let typed_subarg_count = (($tokens | length) - 2)
        let arg_index = (if $trailing_space { $typed_subarg_count + 1 } else { $typed_subarg_count })

        match $resolved_subcommand {
          "switch" => (complete-git-branches)
          "checkout" => (complete-git-branches | append (complete-git-tags) | append (complete-git-files) | uniq | sort)
          "branch" => (complete-git-branches)
          "merge" => (complete-git-branches)
          "rebase" => (complete-git-branches)
          "cherry-pick" => (complete-git-branches | append (complete-git-tags) | uniq | sort)
          "reset" => (complete-git-branches | append (complete-git-tags) | append (complete-git-files) | uniq | sort)
          "restore" => (complete-git-files)
          "add" => (complete-git-files)
          "rm" => (complete-git-files)
          "mv" => (complete-git-files)
          "fetch" => (if $arg_index == 1 { complete-git-remotes } else { complete-git-branches })
          "pull" => (if $arg_index == 1 { complete-git-remotes } else { complete-git-branches })
          "push" => (if $arg_index == 1 { complete-git-remotes } else { complete-git-branches })
          "remote" => (
            if $arg_index == 1 {
              ["add", "rename", "remove", "set-url", "get-url", "show", "prune", "update"]
            } else {
              complete-git-remotes
            }
          )
          "tag" => (complete-git-tags)
          _ => []
        }
      }

      # Scope every Git query (including repository-local aliases) to dotfiles.
      def complete-dt-subcommands-and-aliases [] {
        with-env { GIT_DIR: $"($env.HOME)/.dotfiles", GIT_WORK_TREE: $env.HOME } {
          complete-git-subcommands-and-aliases
        }
      }

      def complete-dt-args [context: string, position?: int] {
        with-env { GIT_DIR: $"($env.HOME)/.dotfiles", GIT_WORK_TREE: $env.HOME } {
          complete-git-args $context ($position | default ($context | str length))
        }
      }


      # Disable nushell prompt indicators since we use starship
      $env.PROMPT_INDICATOR = ""
      $env.PROMPT_INDICATOR_VI_INSERT = ""  
      $env.PROMPT_INDICATOR_VI_NORMAL = ""

      # Custom functions

      def --wrapped pi [id: string, ...args: string] {
        ^ssh $"pi@cm5-($id)" ...$args
      }

      def complete-zellij-sessions [] {
        let raw = (^zellij list-sessions --short --no-formatting | complete)
        if $raw.exit_code != 0 {
          return []
        }
        $raw.stdout
        | lines
        | where {|session| ($session | str trim) != ""}
        | uniq
        | sort
      }

      def --wrapped zac [
        session?: string@"complete-zellij-sessions",
        ...args: string
      ] {
        if ($session | is-empty) {
          ^zellij attach --create ...$args
        } else {
          ^zellij attach --create $session ...$args
        }
      }

      # Wrapped git shorthand with alias-aware completion.
      def --wrapped g [
        command?: string@"complete-git-subcommands-and-aliases",
        ...args: string@"complete-git-args"
      ] {
        if ($command | is-empty) {
          ^git ...$args
        } else {
          ^git $command ...$args
        }
      }

      # Dotfiles git commands with the same completion/flag behavior as `g`.
      def --wrapped dt [
        command?: string@"complete-dt-subcommands-and-aliases",
        ...args: string@"complete-dt-args"
      ] {
        if ($command | is-empty) {
          ^git --git-dir $"($env.HOME)/.dotfiles/" --work-tree $env.HOME ...$args
        } else {
          ^git --git-dir $"($env.HOME)/.dotfiles/" --work-tree $env.HOME $command ...$args
        }
      }

      def dtlg [] {
        lazygit --git-dir $"($env.HOME)/.dotfiles/" --work-tree $env.HOME
      }

      # Nix workflow functions
      def ncheck [] {
        cd $"($env.HOME)/.config/nix"
        git -C $env.HOME --git-dir $"($env.HOME)/.dotfiles" --work-tree $env.HOME diff HEAD -- .config/nix/flake.lock
      }

      def nup [] {
        cd $"($env.HOME)/.config/nix"
        nix flake update --flake $"($env.HOME)/.config/nix"
      }

      def nfull [] {
        cd $"($env.HOME)/.config/nix"
        nix flake update --flake $"($env.HOME)/.config/nix"
        git -C $env.HOME --git-dir $"($env.HOME)/.dotfiles" --work-tree $env.HOME diff HEAD -- .config/nix/flake.lock
        nm
      }

      def nclean [hm_older_than: string = "-30 days", nix_older_than: string = "30d"] {
        # Common local cleanup pass:
        # 1. Drop old Home Manager generations
        # 2. Drop old Nix profile generations
        # 3. Garbage-collect unreachable store paths
        # 4. Deduplicate identical store files
        ^${homeManagerBin} expire-generations $hm_older_than
        nix-collect-garbage --delete-older-than $nix_older_than
        nix store gc
        nix store optimise
      }

      # Zoxide integration with proper directory changing
      def --env z [dir?: string] {
        if ($dir | is-empty) {
          zoxide query -l
        } else {
          let result = (zoxide query $dir)
          if ($result | is-not-empty) {
            cd $result
          } else {
            print $"No match found for '($dir)'"
          }
        }
      }

      def --env zi [] {
        let result = (zoxide query -i)
        if ($result | is-not-empty) {
          cd $result
        }
      }

      # Update Homebrew formulae and casks, then remove all old cached downloads.
      def bup [] {
        brew update
        HOMEBREW_NO_UPGRADE_AUTO_UPDATES_CASKS=1 brew upgrade
        brew cleanup --prune=all
      }

      # Sync the live Homebrew state back into the flake-managed manifest.
      def brew_sync [] {
        ^bash $"($env.HOME)/.config/nix/scripts/sync-homebrew-to-nix.sh"
      }

      # IntelliJ IDEA launcher
      def idea [...args] {
        bash -c $"/Applications/IntelliJ\\ IDEA.app/Contents/MacOS/idea ($args | str join ' ') >/dev/null 2>&1 &"
      }

      # IntelliJ IDEA with directory resolution using zoxide
      def i [dir: string] {
        let resolved = (zoxide query $dir | lines | first)
        if $resolved != "" {
          bash -c $"/Applications/IntelliJ\\ IDEA.app/Contents/MacOS/idea '($resolved)' >/dev/null 2>&1 &"
        } else {
          print $"No match found for '($dir)'"
        }
      }

      # S3 sync function
      def sync_s3 [timestamp: string] {
        aws s3 sync $"s3://controller-development/control/($timestamp)" $"data/control/($timestamp)"
      }

      # Home-manager switch
      def hm [] {
        let temp_dir = (mktemp -d)
        let out_link = $"($temp_dir)/home-manager"
        with-env { PATH: ($env.PATH | prepend "${nixBinDir}") } {
          nix build $"($env.HOME)/.config/nix#homeConfigurations.${homeManagerTarget}.activationPackage" --out-link $out_link
          ^${bashBin} $"($out_link)/activate"
        }
        rm -rf $temp_dir
      }

      # Darwin switch
      def dm [] {
        print "Refreshing sudo credentials for nix-darwin..."
        ^sudo -v
        ^sudo ${bashBin} ${darwinRebuildBin} switch --flake $"($env.HOME)/.config/nix#default"
      }

      # Combined nix switch (Darwin + home-manager), then clean up Homebrew.
      def nm [] {
        dm
        hm
        brew cleanup --prune=all
      }

      # Jellyfin launchd helpers
      def jf_start [] {
        launchctl bootstrap $"gui/(id -u)" $"($env.HOME)/Library/LaunchAgents/org.nix-community.home.jellyfin.plist"
      }

      def jf_stop [] {
        launchctl bootout $"gui/(id -u)/org.nix-community.home.jellyfin"
      }

      def jf_status [] {
        launchctl print $"gui/(id -u)/org.nix-community.home.jellyfin"
        lsof -nP -iTCP:8096 -sTCP:LISTEN
      }

      def jf_logs [] {
        tail -f $"($env.HOME)/.local/state/jellyfin/log/log_(date now | format date '%Y%m%d').log"
      }

      # Open file or directory in VSCode using fzf
      def cz [search_term?: string] {
        let selection = if ($search_term | is-not-empty) {
          (fd --type f --type d --hidden --exclude .git | fzf --query $search_term --select-1 --exit-0 --preview 'if [ -d {} ]; then eza -la --color=always {}; else bat --color=always --style=numbers --line-range=:200 {} 2>/dev/null || cat {}; fi' | complete | get stdout | str trim)
        } else {
          (fd --type f --type d --hidden --exclude .git | fzf --preview 'if [ -d {} ]; then eza -la --color=always {}; else bat --color=always --style=numbers --line-range=:200 {} 2>/dev/null || cat {}; fi' | complete | get stdout | str trim)
        }
        
        if ($selection | is-not-empty) {
          ^code $selection
        }
      }

      # Rebuild macOS Spotlight index
      def spotlight_index_rebuild [] {
        print "Rebuilding macOS Spotlight index..."
        print "This will require sudo access and may take some time."
        
        # Enable indexing on all volumes
        print "Step 1: Enabling indexing on all volumes..."
        sudo mdutil -Ea
        
        # Turn off indexing
        print "Step 2: Turning off indexing..."
        sudo mdutil -ai off
        
        # Turn indexing back on
        print "Step 3: Turning indexing back on..."
        sudo mdutil -ai on
        
        print "Spotlight index rebuild initiated. Indexing will continue in the background."
        print "You can check progress in System Settings > Siri & Spotlight"
      }

      # Basic config
      $env.config = {
        show_banner: false
        edit_mode: vi
        
        history: {
          file_format: "sqlite"
          sync_on_enter: true
        }
        
        completions: {
          algorithm: "fuzzy"
          case_sensitive: false
        }
        
        cursor_shape: {
          vi_insert: "line"       # Vertical line cursor in insert mode
          vi_normal: "block"      # Block cursor in normal mode
        }
        
        keybindings: [
          {
            name: move_word_left_alt_h
            modifier: alt
            keycode: char_h
            mode: [emacs, vi_normal, vi_insert]
            event: { edit: MoveWordLeft }
          }
          {
            name: move_word_right_alt_l
            modifier: alt
            keycode: char_l
            mode: [emacs, vi_normal, vi_insert]
            event: { edit: MoveWordRight }
          }
          {
            name: move_word_left_alt_b
            modifier: alt
            keycode: char_b
            mode: [emacs, vi_normal, vi_insert]
            event: { edit: MoveWordLeft }
          }
          {
            name: move_word_right_alt_f
            modifier: alt
            keycode: char_f
            mode: [emacs, vi_normal, vi_insert]
            event: { edit: MoveWordRight }
          }
        ]
        
        
        hooks: {
          env_change: {
            PWD: [
              # Z directory tracker hook
              {|before, after| 
                if (which zoxide | is-not-empty) {
                  zoxide add $after
                }
              }
            ]
          }
        }
      }
    '';

    # Environment setup
    extraEnv = ''
            # Clear greeting
            $env.config = ($env.config | upsert show_banner false)
            
            # Fix termcap for ghostty
            if $env.TERM? == "xterm-ghostty" {
              $env.TERM = "xterm-256color"
            }
            
            # Shared PATH additions are declared in Home Manager so Nushell keeps the
            # standard Nix user/system bins plus local tool paths available.
            let shared_path_entries = [
      ${lib.concatMapStringsSep "\n" (path: ''"${path}"'') sharedPathEntries}
            ]

            let path_candidates = (
              $shared_path_entries
              | each {|entry| $entry | path expand --no-symlink }
              | append ($env.PATH? | default [])
              | where {|entry| $entry | path exists }
            )

            $env.PATH = (
              $path_candidates
              | reduce -f { seen: [], paths: [] } {|entry, acc|
                  let key = ($entry | path expand)
                  if ($acc.seen | any {|seen| $seen == $key }) {
                    $acc
                  } else {
                    {
                      seen: ($acc.seen | append $key)
                      paths: ($acc.paths | append $entry)
                    }
                  }
                }
              | get paths
            )

            # Load Homebrew-specific environment variables without letting Homebrew
            # reorder PATH ahead of Nix-managed tooling.
            let brew_bin = (which brew | where type == external | get -o 0.path)
            if $brew_bin != null {
              let brew_prefix = (^$brew_bin --prefix | str trim)
              load-env {
                HOMEBREW_PREFIX: $brew_prefix
                HOMEBREW_CELLAR: (^$brew_bin --cellar | str trim)
                HOMEBREW_REPOSITORY: (^$brew_bin --repository | str trim)
              }
              $env.INFOPATH = (
                [$"($brew_prefix)/share/info"]
                | append ($env.INFOPATH? | default "" | split row ":")
                | uniq
                | str join ":"
              )
              if ($env.MANPATH? | default "" | is-not-empty) {
                $env.MANPATH = $":($env.MANPATH | str trim --char ':')"
              }
            }
            
            # Initialize pay-respects (thefuck replacement)
            # Note: pay-respects doesn't have native nushell support yet
            # You can use it by typing 'pay-respects' after a failed command
    '';
  };

  home.file.".config/nushell/completions/git-completions.nu".source =
    "${pkgs.nu_scripts}/share/nu_scripts/custom-completions/git/git-completions.nu";

  home.packages = with pkgs; [
    nushell
    nu_scripts # For completions
    zoxide # Modern z replacement that works with nushell
  ];
}
