# hosts/nixos-laptop/configuration.nix

{ config, pkgs, pkgs-unstable, inputs, variables, ... }: {

  # Disko disk configuration (enable only during fresh install)
  diskoConfig = {
    enable = true;
    device = "/dev/nvme0n1";
    encryption.enable = true;
    swapSize = "16G";
  };

  # GRUB theme (colors driven by variables.theme)
  grub.theme.enable = true;

  # Fingerprint reader (27c6:609c Goodix match-on-chip — built-in libfprint driver, no TOD needed)
  # Also enabled by default via the nixos-hardware framework-amd-ai-300-series module.
  services.fprintd.enable = true;

  # Fingerprint is still used for login/lock, but not for sudo.
  security.pam.services.sudo.fprintAuth = false;

  # TPM2 LUKS unlock (see docs/installation.md for one-time enrolment)
  tpm2Unlock.enable = true;

  # nixos-hardware's framework/amd module defaults power-profiles-daemon to
  # enabled; disable it so it doesn't fight with TLP (used below for charge
  # thresholds).
  services.power-profiles-daemon.enable = false;

  # Hostname
  networking.hostName = "nixos-laptop";

  # Desktop environment
  hyprland.enable = true;
  printing.enable = true;

  # Enabling virtualisation for the system
  virtualisation.enable = true;
  docker.enable = true;

  # Graphics drivers
  amd-graphics.enable = true;
  steam.enable = true;
  gamemode.enable = true;

  # Metasploit database (used with cyber.enable)
  metasploit-db.enable = true;
  wireshark.enable = true;        # Packet capture (used with cyber.enable)


  networking.firewall.allowedTCPPorts = [ 9090 53317 ];
  # 53317 for LocalSend
  networking.firewall.allowedUDPPorts = [ 53317 ];

  # Battery charge thresholds — keeps battery between 80–90% when plugged in.
  # START=80 ensures the EC starts a charge cycle at 79%, so UPower reports
  # 'charging' (not 'pending-charge') and Quickshell shows the charging icon.
  services.tlp = {
    enable = true;
    settings = {
      START_CHARGE_THRESH_BAT0 = 80;
      STOP_CHARGE_THRESH_BAT0  = 90;
    };
  };

  # Home Manager configuration
  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    extraSpecialArgs = {
      inherit inputs variables pkgs-unstable;
    };
    users."${variables.username}" = {
      imports = [
        ./home.nix
        inputs.self.outputs.homeModules.default
      ];
    };
  };

}
