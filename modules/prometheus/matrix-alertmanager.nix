{ config, lib, pkgs, ... }:
{

  services.matrix-alertmanager = {
    enable = true;
    tokenFile = config.age.secrets."ffrn-mon-token".path;
    port = 3200;
    matrixUser = "@ffrn-mon:matrix.org";
    homeserverUrl = "https://matrix-client.matrix.org";
    secretFile = config.age.secrets."matrix-alertmanager-secret".path;
    matrixRooms = [
      {
        receivers = [
          "ffrn-mon-matrix"
        ];
        roomId = "!GbKOGANVDTklQolXEV:matrix.org";
      }
    ];
  };

  systemd.services.matrix-alertmanager.environment = {
    ALERT_LINKS = lib.concatStringsSep "|" [
      "📈 Grafana:{annotations.grafana}"
      "🔥 Prometheus:{generatorURL}"
      #"🔕 Silence:{silenceURL}"
    ];
  };

  age.secrets."ffrn-mon-token" = {
    file = ../../secrets/stats1/ffrn-mon-token.age;
    mode = "0400";
    owner = "root";
    group = "root";
  };

  age.secrets."matrix-alertmanager-secret" = {
    file = ../../secrets/stats1/matrix-alertmanager-secret.age;
    mode = "0400";
    owner = "root";
    group = "root";
  };
}
