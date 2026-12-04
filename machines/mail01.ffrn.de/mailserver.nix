{ config, lib, pkgs, name, ... }:
let
  sources = import ../../npins;
in
{
  imports = [
    (import sources.nixos-mailserver)
    ../../modules/acme.nix
    ../../secrets/${name}/accounts.nix
    ../../secrets/${name}/rspamd.nix
    ./rspamd-proxy.nix
  ];

  security.acme = {
    certs."${config.networking.hostName}.${config.networking.domain}" = {
      extraDomainNames = [
        "mail01.int.ffrn.de"
        "mail.ffrn.de"
      ];
      profile = "classic";
      validMinDays = 30;
      renewInterval = "daily";
      postRun = ''
        systemctl try-reload-or-restart postfix.service dovecot2.service
      '';
    };
  };

  fileSystems = {
    "/var/vmail" = {
      device = "rpool/mail/vmail";
      fsType = "zfs";
    };
    "/var/dkim" = {
      device = "rpool/mail/dkim";
      fsType = "zfs";
    };
  };

  services.unbound.enable = true;

  mailserver = {
    enable = true;
    stateVersion = 5;
    fqdn = "mail.ffrn.de";
    sendingFqdn = "mail01.ffrn.de";
    domains = [
      "ffrn.de"
      "freifunk-rhein-neckar.de"
      "rhein-neckar.freifunk.net"
      "ffrn.net"
      "ffbw.de"
      "ffwhm.de"
      "freifunk-bw.de"
      "freifunk-heidelberg.de"
      "freifunk-ludwigshafen.de"
      "freifunk-mannheim.de"
      "freifunk-odenwald.de"
      "freifunk-weinheim.de"
    ];

    x509.useACMEHost = "${config.networking.hostName}.${config.networking.domain}";

    listeners = {
      # Enable IMAP, SMTP and POP3 over SSL/TLS
      imaps.enable = true;
      pop3s.enable = true; # forum reply mails
      submissions.enable = true;

      # Enable the ManageSieve protocol
      manageSieve.enable = true;
    };

    hierarchySeparator = "/";
  };
}
