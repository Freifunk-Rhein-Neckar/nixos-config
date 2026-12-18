{ config, pkgs, lib, ... }:
let
 grafana-image-renderer-port = 8081;
in {

  imports = [
    ./acme.nix
    ./nginx.nix
  ];

  services.grafana = {
    enable = true;
    settings = {
      "auth.anonymous" = {
        enabled = true;
        org_name = "FFRN";
      };
      server = {
        protocol = "socket";
        root_url = "https://stats.ffrn.de";
      };
      rendering.callback_url = "https://stats1.ffrn.de";
      rendering.server_url = "http://localhost:${builtins.toString grafana-image-renderer-port}/render";
      rendering.renderer_token = "$__file{${config.age.secrets."grafana-renderer_token".path}}";

      smtp = {
        enabled = true;
        host = "$__file{${config.age.secrets."smtp-host".path}}";
        user = "$__file{${config.age.secrets."smtp-user".path}}";
        password = "$__file{${config.age.secrets."smtp-password".path}}";
        skip_verify = false;
        from_address = "$__file{${config.age.secrets."smtp-from_address".path}}";
        from_name = "FFRN Grafana";
      };

      "auth.generic_oauth" = {
        enabled = true;
        name = "idm.ffrn.de";
        client_id = "grafana";
        client_secret = "$__file{${config.age.secrets."grafana-oauth-client-secret".path}}";
        auth_url = "https://idm.ffrn.de/ui/oauth2";
        token_url = "https://idm.ffrn.de/oauth2/token";
        api_url = "https://idm.ffrn.de/oauth2/openid/grafana/userinfo";
        login_attribute_path = "preferred_username";
        scopes = "openid email profile groups";
        use_pkce = true;
        use_refresh_token = true;
        allow_sign_up = true;
        allow_assign_grafana_admin = true;
        role_attribute_path = "contains(grafana_role[*], 'GrafanaAdmin') && 'GrafanaAdmin' || contains(grafana_role[*], 'Admin') && 'Admin' || contains(grafana_role[*], 'Editor') && 'Editor' || 'Viewer'";
        groups_attribute_path = "groups";
        auto_login = false;
      };

      security.secret_key = "$__file{${config.age.secrets."grafana-secret_key".path}}";
    };
    provision = {
      enable = true;
      datasources.settings.datasources = [
        {
          name = "prometheus.${builtins.toString config.networking.domain}";
          url = "http://prometheus.int.ffrn.de:9090";
          isDefault = true;
          type = "prometheus";
          editable = false;
        }
        {
          name = "influxdb.${builtins.toString config.networking.domain}";
          url = "http://influxdb.int.ffrn.de:8086";
          type = "influxdb";
          editable = false;
          jsonData.dbName = "ffrn";
        }
      ];
    };
    declarativePlugins = with pkgs.grafanaPlugins; [
      # marcusolsson-dynamictext-panel
      grafana-piechart-panel
      # blackmirror1-singlestat-math-panel
      marcusolsson-dynamictext-panel
      grafana-worldmap-panel
    ];
  };

  services.grafana-image-renderer = {
    enable = true;
    settings = {
      server.addr = "[::]:8081";
    };
  };

  systemd.services.grafana-image-renderer.serviceConfig = {
    EnvironmentFile = config.age.secrets.grafana-renderer-env.path;
  };

  services.nebula.networks."ffrn".firewall.inbound = if (lib.hasAttr "ffrn" config.services.nebula.networks && config.services.nebula.networks.ffrn.enable) then [
    {
      host = "any";
      port = grafana-image-renderer-port;
      proto = "tcp";
      groups = [ "noc" "prometheus" "grafana" ];
    }
  ] else [];

  networking.firewall.extraInputRules = ''
    ${ if (lib.hasAttr "ffrn" config.services.nebula.networks && config.services.nebula.networks.ffrn.enable) then ''
      iifname "${config.services.nebula.networks."ffrn".tun.device}" tcp dport ${builtins.toString grafana-image-renderer-port} counter accept comment "grafana-image-renderer: accept from nebula"
    '' else ""}
  '';

  systemd.services.nginx.serviceConfig.SupplementaryGroups = [ "grafana" ];

  services.nginx.virtualHosts."stats.ffrn.de" = {
    serverAliases = [
      "stats.int.ffrn.de"
      "stats1.ffrn.de"
      "stats1.int.ffrn.de"
    ];
    default = true;
    locations."/" = {
      proxyPass = "http://unix:${config.services.grafana.settings.server.socket}";
    };
    locations."/api/" = {
      proxyPass = "http://unix:${config.services.grafana.settings.server.socket}";
      extraConfig = ''
        if ($request_method = 'OPTIONS') {
            add_header 'Access-Control-Allow-Origin' 'https://map.ffrn.de' always;
            add_header 'Access-Control-Allow-Methods' 'GET, POST, OPTIONS, PUT, DELETE, PATCH' always;
            add_header 'Access-Control-Allow-Headers' 'Authorization, Content-Type, Accept, X-Disable-Compression, X-Grafana-Org-Id, x-datasource-uid' always;
            add_header 'Access-Control-Max-Age' 1728000;
            add_header 'Content-Type' 'text/plain charset=UTF-8';
            add_header 'Content-Length' 0;
            return 204;
        }
        add_header 'Access-Control-Allow-Methods' 'GET, POST, HEAD, OPTIONS' always;
        add_header 'Access-Control-Allow-Origin' 'https://map.ffrn.de' always;
        add_header 'Access-Control-Allow-Headers' 'Authorization, Content-Type, Accept, X-Disable-Compression, X-Grafana-Org-Id, x-datasource-uid' always;
      '';
    };
    locations."/api/live/" = {
      proxyPass = "http://unix:${config.services.grafana.settings.server.socket}";
      proxyWebsockets = true;
    };
    locations."/render/" = {
      proxyPass = "http://unix:${config.services.grafana.settings.server.socket}";
      extraConfig = ''
        proxy_next_upstream error timeout invalid_header http_500 http_502 http_503 http_504;
        add_header X-FFRN-LOCAL-Cache-Status $upstream_cache_status;
        proxy_cache rendercache;
        proxy_cache_valid 300s;
        proxy_cache_lock on;
        proxy_cache_lock_age 60s;
        proxy_cache_lock_timeout 60s;
        proxy_ignore_headers Cache-Control Expires;
        proxy_cache_use_stale error timeout invalid_header updating http_500 http_502 http_503 http_504;
      '';
    };
    locations."=/metrics" = {
      proxyPass = "http://unix:${config.services.grafana.settings.server.socket}";
      extraConfig = ''
        allow 192.168.100.0/24;     # nebula
        allow 89.58.15.197/32;      # stats1.ffrn.de
        allow 2a03:4000:60:11f::/64; # stats1.ffrn.de
        allow 127.0.0.0/8;
        allow ::1;
        deny  all;
      '';
    };
    forceSSL = true;
    useACMEHost = "${config.networking.hostName}.${config.networking.domain}";
  };

  services.nginx.proxyCachePath."rendercache" = {
    enable = true;
    maxSize = "1024M";
    levels = "1:2";
    keysZoneSize = "10m";
    keysZoneName = "rendercache";
    inactive = "10m";
  };

  services.nginx.virtualHosts."s.ffrn.de" = {
    redirectCode = 308;
    globalRedirect = "stats.ffrn.de";
    forceSSL = true;
    useACMEHost = "${config.networking.hostName}.${config.networking.domain}";
  };

  security.acme = {
    certs."${config.networking.hostName}.${config.networking.domain}" = {
      extraDomainNames = [
        "stats1.int.ffrn.de"
        "stats1.ffrn.de"
        "stats.int.ffrn.de"
        "stats.ffrn.de"
        "s.ffrn.de"
      ];
    };
  };

  age.secrets = lib.listToAttrs (map (name: {
    name = name;
    value = {
      file = ../secrets/stats1/${name}.age;
      mode = "0400";
      owner = "grafana";
      group = "grafana";
    };
  }) [ "smtp-user" "smtp-host" "smtp-password" "smtp-from_address" "grafana-oauth-client-secret" "grafana-secret_key" "grafana-renderer_token" "grafana-renderer-env" ] );

}
