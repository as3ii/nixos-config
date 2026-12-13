{ modulesPath, ... }:

{
  imports = [ "${modulesPath}/profiles/qemu-guest.nix" ];

  # Enable QEMU guest agent
  services.qemuGuest.enable = true;

  # https://wiki.nixos.org/wiki/Systemd/networkd
  systemd.network = {
    enable = true;

    # Initialize interfaces
    # https://www.freedesktop.org/software/systemd/man/latest/systemd.network.html
    links = {
      "30-virtio" = {
        matchConfig.Driver = "virtio_net";
        linkConfig.Name = "lan0";
      };
    };
  };
}
