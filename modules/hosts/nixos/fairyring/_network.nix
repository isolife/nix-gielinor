{ config, ... }:

let
  secret = config.sops.placeholder;
in
{
  # Static IPv4 (RackNerd has no DHCP). Address and gateway stay out of git: sops-nix writes the networkd file
  # during activation, before networkd starts. The NIC is matched by MAC, so a renamed interface can't strand the box.
  networking.useDHCP = false;
  networking.useNetworkd = true;
  networking.nameservers = [
    "1.1.1.1"
    "8.8.8.8"
  ];

  sops.secrets.vps_ipv4 = { };
  sops.secrets.vps_gateway = { };
  sops.templates."10-wan.network" = {
    path = "/etc/systemd/network/10-wan.network";
    mode = "0444";
    restartUnits = [ "systemd-networkd.service" ];
    content = ''
      [Match]
      MACAddress=00:16:3c:98:08:a1

      [Network]
      Address=${secret.vps_ipv4}/24
      Gateway=${secret.vps_gateway}
      LLMNR=no
      MulticastDNS=no

      [Link]
      RequiredForOnline=routable
    '';
  };
}
