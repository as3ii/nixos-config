{ config, pkgs, ... }:

let
  playerctl-helper = pkgs.writeShellScriptBin "playerctl-helper" (builtins.readFile ./playerctl-helper.sh);
in
{
  imports = [ ./noctalia.nix ];

  wayland.systemd.target = "niri.service";

  # Ensure basic programs are installed
  programs = {
    alacritty.enable = true; # Terminal
    # App launcher
    fuzzel = {
      enable = true;
      settings = {
        colors = {
          background = "070722ff";
          text = "ffffffff";
          prompt = "a9aefeff";
          placeholder = "9bfeceff";
          input = "fff59bff";
          match = "9bfeceff";
          selection = "fff59bff";
          selection-text = "a9aefeff";
          selection-match = "000000ff";
          counter = "a9eafeff";
          border = "fff59bff";
        };
      };
    };
  };

  # Ensure basic services are enabled
  services = {
    network-manager-applet.enable = true; # Keeping it because noctalia don't handle 802.1X/WPA2 Enterprise
    # Clipboard history
    cliphist = {
      enable = true;
      allowImages = true;
    };
    # Idle management daemon
    swayidle = {
      enable = true;
      extraArgs = [ "-w" ];
      events = {
        # "before-sleep" = "${pkgs.swaylock}/bin/swaylock -f";
      };
      timeouts = [
        # 5 minutes
        # https://github.com/niri-wm/niri/issues/3295
        { timeout = 300; command = "${pkgs.niri}/bin/niri msg action power-off-monitors"; }
      ];
    };
  };

  home.packages = with pkgs; [
    brightnessctl
    networkmanagerapplet
    playerctl
    playerctl-helper
  ] ++ (with pkgs.kdePackages; [
    breeze
    breeze.qt5
    breeze-icons
    ark # GUI archive manager
    dolphin # GUI file manager
    kio # Network shares
    kio-fuse
    discover # GUI flatpak handling
    gwenview # Image viewer
  ]);

  home.pointerCursor = {
    enable = true;
    package = pkgs.kdePackages.breeze;
    name = "Breeze";
    gtk.enable = config.gtk.enable;
  };

  xdg.configFile."niri/config.kdl".source = ./niri.kdl;

  qt = {
    enable = true;
    platformTheme.name = "qtct";
    style.name = "Breeze";
  };
  gtk = {
    enable = true;
    colorScheme = "dark";
    theme = {
      package = pkgs.gnome-themes-extra;
      name = "Adwaita-dark";
    };
    gtk4.theme = config.gtk.theme;
  };
}
