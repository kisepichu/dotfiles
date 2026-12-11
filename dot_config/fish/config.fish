function __is_wsl
    string match -qi "*microsoft*" (uname -r)
end

function __is_macos
    test (uname -s) = Darwin
end

function __path_prepend
    for dir in $argv
        if test -d "$dir"; and not contains -- "$dir" $PATH
            set -gx PATH "$dir" $PATH
        end
    end
end

# macOS gives ssh sessions no locale; only the terminal app or an ssh client
# with `SendEnv LANG` (Ubuntu's and macOS's, not NixOS's) sets one. Without it
# the C locale shows Japanese as escapes.
if __is_macos; and not set -q LANG; and not set -q LC_ALL
    set -gx LANG en_US.UTF-8
end

set -gx REPOS "$HOME/repos"
set -gx TRASH "$HOME/_trash"
set -gx SAVE "$HOME/_save"

# path_helper appends Homebrew after /usr/bin, so Apple's git 2.50 shadowed the
# Brewfile's; ~/.config/git/config's hook.* needs Git 2.54+.
if __is_macos
    fish_add_path --move --path /opt/homebrew/bin /opt/homebrew/sbin
end

__path_prepend "$HOME/.local/bin"
__path_prepend "$HOME/.cargo/bin"
__path_prepend "$HOME/.elan/bin"
__path_prepend "$HOME/gems/bin"

# Same default PNPM_HOME as `pnpm setup`; pnpm 11+ links global binaries into $PNPM_HOME/bin.
set -l pnpm_home "$HOME/.local/share/pnpm"
if __is_macos
    set pnpm_home "$HOME/Library/pnpm"
end
if test -n "$PNPM_HOME"
    set pnpm_home "$PNPM_HOME"
end
if test -d "$pnpm_home"
    set -gx PNPM_HOME "$pnpm_home"
    __path_prepend "$PNPM_HOME" "$PNPM_HOME/bin"
end

if test -d "$HOME/.dotnet"
    set -gx DOTNET_ROOT "$HOME/.dotnet"
    __path_prepend "$DOTNET_ROOT" "$DOTNET_ROOT/tools"
end

if __is_wsl
    set -gx WREPOS /mnt/c/repos

    # wslvar launches chcp.com, powershell.exe and chcp.com again (3-8 s per call), and WSL's
    # wslhost.exe keeps a handle to each of them, so they stay in the kernel as zombie processes
    # until `wsl --shutdown`. Every fish start ran it, including the non-interactive ones that
    # ssh's ProxyCommand starts through $SHELL. Resolve the Windows home once and cache it;
    # remove the cache file if the Windows profile ever moves.
    set -l cache_dir "$HOME/.cache/fish"
    if test -n "$XDG_CACHE_HOME"
        set cache_dir "$XDG_CACHE_HOME/fish"
    end
    set -l windows_home_cache "$cache_dir/windows-home"
    set -l windows_home
    if test -r "$windows_home_cache"
        read windows_home <"$windows_home_cache"
    end
    if test -z "$windows_home"; or not test -d "$windows_home"
        set windows_home
        if command -q wslvar; and command -q wslpath
            # wslvar runs powershell.exe, which inherits and drains stdin; without </dev/null it eats the
            # sftp/scp protocol bytes in non-interactive ssh sessions and the transfer hangs.
            set -l windows_profile (wslvar USERPROFILE </dev/null 2>/dev/null)
            # When interop fails (powershell.exe can time out) wslvar prints an empty line, and
            # `wslpath ""` returns ".", which would pass the -d test below as WHOME=".".
            if test -n "$windows_profile"
                set windows_home (wslpath "$windows_profile" 2>/dev/null)
            end
        end
        if test -n "$windows_home"; and test -d "$windows_home"
            mkdir -p "$cache_dir"; and printf '%s\n' "$windows_home" >"$windows_home_cache"
        else
            set windows_home
        end
    end
    if test -n "$windows_home"
        set -gx WHOME "$windows_home"
        set -gx DOWNLOAD "$windows_home/Downloads"
    end

    __path_prepend /mnt/c/Windows /mnt/c/Windows/system32

    if command -q wslview
        set -gx BROWSER wslview
    end

    if test -d /mnt/c/Windows/Fonts
        set -gx TYPST_FONT_PATHS "/mnt/c/fonts:/mnt/c/Windows/Fonts"
    end
end

if __is_macos; and command -q open
    set -gx BROWSER open
end

set -l current_tty (tty 2>/dev/null)
if test $status -eq 0
    set -gx GPG_TTY "$current_tty"
end

if test -d "$HOME/gems"
    set -gx GEM_HOME "$HOME/gems"
end

if command -q mise
    mise activate fish | source
end

if not set -q STARSHIP_CONFIG; and test -f "$HOME/.config/starship.toml"
    set -gx STARSHIP_CONFIG "$HOME/.config/starship.toml"
end

if command -q nvim
    set -gx EDITOR nvim
end

if status is-interactive
    alias reb="exec fish -l"
    alias python=python3
    alias pip=pip3
    alias ll="ls -alF"
    alias la="ls -A"
    alias l="ls -CF"
    alias mtu="sudo ip link set eth0 mtu 1404"

    if command -q nvim
        alias vim=nvim
    end

    if command -q pnpm
        alias npm=pnpm
    end

    if __is_wsl
        alias clip="clip.exe"

        if command -q powershell.exe; and test -f /bin/paste.ps1
            alias paste="powershell.exe /bin/paste.ps1"
        end
    end

    if command -q gh
        gh completion -s fish | source
    end

    if test "$SHLVL" = 1
        alias tm="tmux -2 attach || tmux -2 new-session \\; source-file ~/.tmux/new-session"
    end

    function tmux-reset-layout
        tmux select-layout (tmux show-options -gv @layout_pc)
    end
end

function __unique_destination
    set -l directory "$argv[1]"
    set -l name "$argv[2]"
    set -l destination "$directory/$name"
    if not test -e "$destination"
        echo "$destination"
        return 0
    end

    set -l stamp (date +%Y%m%d%H%M%S)
    set -l index 1
    while test -e "$directory/$name.$stamp.$index"
        set index (math $index + 1)
    end
    echo "$directory/$name.$stamp.$index"
end

function del
    if test (count $argv) -eq 0
        return 1
    end
    mkdir -p "$TRASH"
    for target in $argv
        set -l destination (__unique_destination "$TRASH" (basename "$target"))
        command mv -- "$target" "$destination"
    end
end

function save
    if test (count $argv) -eq 0
        return 1
    end
    mkdir -p "$SAVE"
    for target in $argv
        set -l destination (__unique_destination "$SAVE" (basename "$target"))
        command cp -R -- "$target" "$destination"
    end
end

function browse
    if test (count $argv) -eq 0
        return 1
    end

    set -l target (realpath "$argv[1]")
    if set -q BROWSER
        "$BROWSER" "$target"
    else if __is_macos; and command -q open
        open "$target"
    else
        xdg-open "$target"
    end
end

if command -q starship
    starship init fish | source
end

if command -q zoxide
    zoxide init fish | source
end

if set -q TERM_PROGRAM; and test "$TERM_PROGRAM" = vscode; and command -q code
    set -l integration_path (code --locate-shell-integration-path fish 2>/dev/null)
    if test -n "$integration_path"; and test -f "$integration_path"
        source "$integration_path"
    end
end
