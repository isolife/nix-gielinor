# kitty watcher (kitty.nix): while `ssh` runs in a window, its tab reads "<alias> · <folder>".
# The zsh `ssh` wrapper puts the alias you typed in the window's `ssh_alias` user var and runs
# `kitten ssh`, whose shell integration on the remote titles the window "<hostname>: <folder>"
# (or "<hostname>: <command>" while one runs). This swaps the remote hostname for the alias.


def on_title_change(boss, window, data):
    alias = window.user_vars.get("ssh_alias")
    if not alias or not data.get("from_child"):
        return
    title = data["title"]
    # "pve: /etc" from kitty's integration, "nixos · ~" from the server's oh-my-posh
    for sep in (": ", " · "):
        if sep in title:
            title = title.split(sep, 1)[1]
            break
    tab = window.tabref()
    if tab is not None:
        tab.set_title(f"{alias} · {title}")
