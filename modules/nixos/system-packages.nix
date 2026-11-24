{ pkgs, ... }: {

  environment.systemPackages = with pkgs; [
    acpi
    curl
    dex
    dosfstools
    e2fsprogs
    ntfs3g
    git
    inetutils
    man-db
    man-pages
    procps
    texinfo
    tealdeer
    tree
    unzip
    util-linux
    vim
    wget
    zip
    coreutils
    nerd-fonts.jetbrains-mono
    gnumake
    openssl
    python3
    ncdu
    rclone
  ];

  programs.direnv = {
    enable = true;
    nix-direnv.enable = true;
  };

  programs.zsh.enable = true;
  programs.bash.enable = true;

  environment.variables.EDITOR = "nvim";
  
}
