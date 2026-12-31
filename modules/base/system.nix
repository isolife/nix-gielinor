{
  flake.modules.nixos.base =
    { config, ... }:
    {
      networking.hostName = config.host.name;
      system.stateVersion = config.host.state.version;

      time.timeZone = "Europe/Oslo";
      i18n.defaultLocale = "en_US.UTF-8";
      console.keyMap = "no";

      networking.firewall.enable = true;

      # Compressed swap in RAM: builds on the host itself (deploys build there) spike memory
      zramSwap.enable = true;
    };

  flake.modules.darwin.base =
    { config, ... }:
    {
      networking = {
        hostName = config.host.name;
        computerName = config.host.name;
      };
      system.stateVersion = config.host.state.darwin;
      time.timeZone = "Europe/Oslo";
    };
}
