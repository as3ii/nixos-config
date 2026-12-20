{ config, lib, pkgs, ... }:

let
  cfg = config.homepage;
  settingsFormat = pkgs.formats.yaml { };
in
{
  options.homepage = {
    enable = lib.mkEnableOption "Whether to enable homepage-dashboard.";

    port = lib.mkOption {
      type = lib.types.port;
      default = 8080;
      description = "The TCP port to serve the homepage-dashboard service at.";
    };

    bookmarks = lib.mkOption {
      type = settingsFormat.type;
      description = ''
        Homepage bookmarks configuration.
        See <https://gethomepage.dev/configs/bookmarks/>.
      '';
      default = [ ];
    };

    services = lib.mkOption {
      type = settingsFormat.type;
      description = ''
        Homepage services configuration.
        See <https://gethomepage.dev/configs/services/>.
      '';
      default = [ ];
    };

    widgets = lib.mkOption {
      type = settingsFormat.type;
      description = ''
        Homepage widgets configuration.
        See <https://gethomepage.dev/widgets/>.
      '';
      default = [ ];
    };

    settings = lib.mkOption {
      type = settingsFormat.type;
      description = ''
        Homepage settings configuration.
        See <https://gethomepage.dev/configs/settings/>.
      '';
      default = [ ];
    };

    allowedHosts = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [
        "localhost:${toString cfg.port}"
        "127.0.0.1:${toString cfg.port}"
        "[::1]:${toString cfg.port}"
      ];
      example = lib.literalExpression ''
        [
          my-domain.com
          192.168.0.1:8080
          [fd00::2]:8080
        ]
      '';
      description = ''
        List of IP:port and/or domains which can be used to reach homepage-dashboard.
      '';
    };

    openFirewall = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Whether to open the firewall for the homepage-dashboard web interface.";
    };
  };

  config = lib.mkIf cfg.enable {
    services.homepage-dashboard = {
      enable = true;
      listenPort = cfg.port;
      openFirewall = cfg.openFirewall;
      allowedHosts = "${(lib.concatStringsSep "," cfg.allowedHosts)}";
      bookmarks = cfg.bookmarks;
      widgets = cfg.widgets;
      services = cfg.services;
      settings = cfg.settings;
    };

    # Enable dual-stack networking
    systemd.services.homepage-dashboard.environment.HOSTNAME = "::";
  };
}
