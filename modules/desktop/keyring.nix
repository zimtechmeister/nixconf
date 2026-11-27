{
  flake.nixosModules.keyring = {
    services.gnome.gnome-keyring.enable = true;

    # Use GNOME Keyring's gcr-ssh-agent instead of OpenSSH's ssh-agent so SSH key
    # passphrases can be saved in the keyring and unlocked automatically on login.
    services.gnome.gcr-ssh-agent.enable = true;
    programs.ssh.startAgent = false;

    # Ensure shells outside systemd-managed sessions (e.g. Hyprland via greetd)
    # point SSH_AUTH_SOCK to gcr-ssh-agent without clobbering agent forwarding.
    environment.extraInit = ''
      if [ -z "$SSH_AUTH_SOCK" ] && [ -n "$XDG_RUNTIME_DIR" ]; then
        export SSH_AUTH_SOCK="$XDG_RUNTIME_DIR/gcr/ssh"
      fi
    '';

    # Unlock the keyring automatically on login (greetd delegates its PAM stack to login)
    security.pam.services.login.enableGnomeKeyring = true;
  };
}
