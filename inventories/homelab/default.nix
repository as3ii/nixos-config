{ config, lib, ... }:

let
  cfg = config.cluster;
  proxiedServicesScheme = "http${lib.optionalString (cfg.tls.mode != "disabled") "s"}";

in
{
  imports = [ ../../modules/cluster ];

  cluster = {
    # This is an inventory file, must be handled carefully and kept updated

    # DNS stuff
    domain = "tn.lorenzodebe.com";
    adminEmail = "web@lorenzodebe.com";
    serial = 2026121000; # YYYYMMDDNN, date + counter
    ttl = 3600;
    zoneFiles = [
      ./tn.lorenzodebe.com.zone.nix
      ./88.168.192.in-addr.arpa.zone.nix # 192.168.88/24
    ];

    ipv4Network = "192.168.88.0/24";
    ipv6Network = "fd88::/64";
    ipv4Gateway = "192.168.88.1";
    ipv6Gateway = "fd88::1";

    nodes = {
      trickster = {
        ipv4 = "192.168.88.2";
        ipv6 = "fd88::2";
        interface = "lan0";
        dnsRole = "primary";
        proxy = true;
      };
      rpi3 = {
        ipv4 = "192.168.88.3";
        ipv6 = "fd88::3";
        interface = "enxb827eba700b8";
        dnsRole = "secondary";
        proxy = true;
      };
    };

    auth = {
      enable = true;
      node = "trickster";
      vhost = "auth";
      port = 9091;
      sopsSecretsFile = ../../secrets/homelab/authelia.yaml;
      sopsUsersDBFile = ../../secrets/homelab/authelia-users.yaml.enc;
    };

    services = {
      gatus = {
        nodes = [ "rpi3" ];
        port = 8080;
        scheme = "http";
        expose = "proxy";
        auth = "none";
        otherOptions = {
          openFirewall = true;
          endpoints =
            let
              proxiedServicesName = s: "HTTP${lib.optionalString (cfg.tls.mode != "disabled") "S"} ${s}";
              mkVhostsDns = vhost: {
                name = "DNS ${vhost}";
                group = "DNS";
                interval = "60s";
                url = "127.0.0.1";
                dns = {
                  query-name = "${vhost}.${cfg.domain}";
                  query-type = "CNAME";
                };
                conditions = [
                  "[DNS_RCODE] == NOERROR"
                  "[BODY] == proxy.${cfg.domain}."
                ];
                alerts = [{ type = "telegram"; }];
              };
              tlsInsecure = (cfg.tls.mode == "acme" && cfg.tls.acme.server == "le-staging") || cfg.tls.mode == "manual";
            in
            (# ICMP nodes
              lib.concatMap
                (node: [
                  {
                    name = "IPv4 ${node}";
                    group = "Nodes";
                    interval = "30s";
                    url = "icmp://${cfg.nodes.${node}.ipv4}";
                    conditions = [ "[CONNECTED] == true" ];
                    alerts = [{ type = "telegram"; }];
                  }
                ] ++ lib.optional (cfg.nodes.${node}.ipv6 != null)
                  {
                    name = "IPv6 ${node}";
                    group = "Nodes";
                    interval = "30s";
                    url = "icmp://${cfg.nodes.${node}.ipv6}";
                    conditions = [ "[CONNECTED] == true" ];
                    alerts = [{ type = "telegram"; }];
                  }
                )
                (lib.attrNames cfg.nodes)
            ) ++ (# HTTP/HTTPS proxy
              lib.concatMap
                (node: [
                  {
                    name = "HTTP ${node}";
                    group = "Reverse proxies";
                    interval = "60s";
                    url = "http://${node}.${cfg.domain}";
                    client.ignore-redirect = true;
                    conditions =
                      if cfg.tls.mode != "disabled"
                      then [ "[STATUS] == 301" ]
                      else [ "[STATUS] < 300" ];
                    alerts = [{ type = "telegram"; }];
                  }
                ] ++ lib.optional (cfg.tls.mode != "disabled")
                  {
                    name = "HTTPS ${node}";
                    group = "Reverse proxies";
                    interval = "60s";
                    url = "https://${node}.${cfg.domain}";
                    # Ignore certificate chain validity if using LE staging or manual certificate
                    client.insecure = tlsInsecure;
                    conditions = [
                      "[STATUS] < 300"
                      "[CERTIFICATE_EXPIRATION] > 48h"
                    ];
                    alerts = [{ type = "telegram"; }];
                  }
                )
                (builtins.attrNames (lib.filterAttrs (_: n: n.proxy) cfg.nodes))
            ) ++ (# Main NameServers DNS check
              map
                (node:
                  {
                    name = "NS ${node}";
                    group = "Name Servers";
                    interval = "60s";
                    url = "${cfg.nodes.${node}.ipv4}";
                    dns = {
                      query-name = "${node}.${cfg.domain}";
                      query-type = "A";
                    };
                    conditions = [
                      "[DNS_RCODE] == NOERROR"
                      "[BODY] == ${cfg.nodes.${node}.ipv4}"
                    ];
                    alerts = [{ type = "telegram"; }];
                  }
                )
                (builtins.attrNames (lib.filterAttrs (_: n: n.dnsRole != "none") cfg.nodes))
            ) ++ (
              # DNS over HTTPS
              lib.optional (cfg.services.doh.nodes != [ ]) (
                {
                  name = "DoH (SOA)";
                  group = "Name Servers";
                  interval = "60s";
                  # NOTICE: this query SOA for tn.lorenzodebe.com following RFC8484
                  url = "${proxiedServicesScheme}://doh.${cfg.domain}/dns-query?dns=AAABAAABAAAAAAAAAnRuC2xvcmVuem9kZWJlA2NvbQAABgAB";
                  headers.accept = "application/dns-message";
                  client.insecure = tlsInsecure;
                  conditions = [
                    "[STATUS] == 200"
                  ];
                  alerts = [{ type = "telegram"; }];
                }
              )
            ) ++ (
              # DNS of vhosts
              (lib.concatMap
                (service: (map (vhost: mkVhostsDns vhost)) (cfg.services.${service}.vhost))
                (builtins.attrNames (lib.filterAttrs (_: s: s.nodes != [ ]) cfg.services))
              ) ++ lib.optional cfg.auth.enable (
                mkVhostsDns cfg.auth.vhost
              )
            ) ++ (
              # HTTP(S) vhosts
              (lib.concatMap
                (service:
                  (map
                    (vhost:
                      {
                        name = proxiedServicesName vhost;
                        group = "Services";
                        interval = "60s";
                        url = "${proxiedServicesScheme}://${vhost}.${cfg.domain}";
                        client = {
                          ignore-redirect = cfg.services.${service}.auth != "none";
                          insecure = tlsInsecure;
                        };
                        conditions = [
                          (if cfg.services.${service}.auth == "none" then "[STATUS] < 300" else "[STATUS] == 302")
                          "[RESPONSE_TIME] < 500" # Must respond in less then 500ms
                        ];
                        alerts = [{ type = "telegram"; }];
                      }
                    )
                  )
                    (cfg.services.${service}.vhost)
                )
                (builtins.attrNames (lib.filterAttrs
                  (n: s: s.nodes != [ ] && s.expose == "proxy" && n != "pr-tracker" && n != "doh")
                  cfg.services))
              ) ++ lib.optional (cfg.services.pr-tracker.nodes != [ ]) (
                # Handle cold start of pr-tracker
                let
                  vhost = lib.head cfg.services.pr-tracker.vhost;
                  service = "pr-tracker";
                in
                {
                  name = proxiedServicesName vhost;
                  group = "Services";
                  interval = "60s";
                  url = "${proxiedServicesScheme}://${vhost}.${cfg.domain}";
                  client = {
                    ignore-redirect = cfg.services.${service}.auth != "none";
                    timeout = "30s";
                    insecure = tlsInsecure;
                  };
                  conditions = [
                    (if cfg.services.${service}.auth == "none" then "[STATUS] < 300" else "[STATUS] == 302")
                  ];
                  alerts = [{ type = "telegram"; }];
                }
              ) ++ lib.optional cfg.auth.enable (
                # Handle auth vhost
                let
                  vhost = cfg.auth.vhost;
                in
                {
                  name = proxiedServicesName vhost;
                  group = "Services";
                  interval = "60s";
                  url = "${proxiedServicesScheme}://${vhost}.${cfg.domain}/api/health";
                  client = {
                    insecure = tlsInsecure;
                  };
                  conditions = [
                    "[STATUS] < 300"
                    "[RESPONSE_TIME] < 500" # Must respond in less then 500ms
                  ];
                  alerts = [{ type = "telegram"; }];
                }
              )
            );
          environmentFile = config.sops.templates.gatus.path;
          alerting = {
            telegram = {
              id = "\${TELEGRAM_ID}";
              token = "\${TELEGRAM_TOKEN}";
              default-alert = {
                enabled = true;
                failure-threshold = 2;
                success-threshold = 2;
                send-on-resolved = true;
                description = "health check failed";
              };
            };
          };
        };
      };
      searx = {
        nodes = [ "trickster" ];
        port = 8081;
        scheme = "http";
        expose = "proxy";
        auth = "none";
        vhost = [ "searx" "search" ];
        otherOptions = {
          secretKeyFile = config.sops.templates.searx-secret.path;
          openFirewall = true;
        };
      };
      pr-tracker = {
        nodes = [ "trickster" ];
        port = 8082;
        scheme = "http";
        expose = "proxy";
        auth = "none";
        otherOptions = {
          githubTokenFile = config.sops.secrets.pr-tracker-gh-token.path;
          userAgent = "pr-tracker (as3ii)";
          openFirewall = true;
        };
      };
      homepage = {
        nodes = [ "rpi3" "trickster" ];
        port = 8083;
        scheme = "http";
        expose = "proxy";
        auth = "none";
        otherOptions = {
          openFirewall = true;
          allowedHosts = (
            [ "${builtins.head cfg.services.homepage.vhost}.${cfg.domain}" ]
            ++ map (n: "${cfg.nodes.${n}.ipv4}:${toString cfg.services.homepage.port}") cfg.services.homepage.nodes
            ++ map (n: "[${cfg.nodes.${n}.ipv6}]:${toString cfg.services.homepage.port}") (
              builtins.filter (n: cfg.nodes.${n}.ipv6 != null) cfg.services.homepage.nodes
            )
          );
          settings = {
            theme = "dark";
            color = "neutral";
          };
          services = [
            {
              Services =
                # Filter to remove empty widget arrays
                map (element: lib.filterAttrsRecursive (_: value: value != [ ]) element) (
                  map
                    (service:
                      {
                        "${service}" = {
                          icon = "sh-${
                            # Set/fix icons between the ones available at https://selfh.st/icons/
                            if service == "searx" then "searxng"
                            else if service == "pr-tracker" then "nixos"
                            else service
                          }";
                          href = "${proxiedServicesScheme}://${builtins.head cfg.services.${service}.vhost}.${cfg.domain}";
                        }
                        # See https://gethomepage.dev/widgets/services/
                        // lib.optionalAttrs (service == "gatus") {
                          widget = {
                            type = "gatus";
                            url = "${proxiedServicesScheme}://${builtins.head cfg.services.gatus.vhost}.${cfg.domain}";
                          };
                        };
                      }
                    )
                    (builtins.attrNames (lib.filterAttrs
                      (n: s: s.nodes != [ ] && s.expose == "proxy" && n != "doh")
                      cfg.services))
                );
            }
            {
              Others = [
                {
                  Proxmox = {
                    icon = "sh-proxmox";
                    href = "192.168.88.40:8006";
                    # widget = {
                    #   type = "proxmox";
                    #   url = "https://192.168.88.40:8006";
                    #   username = ""; # token_id
                    #   password = ""; # token_secret
                    #   # node = "nuc"; # optional
                    # };
                  };
                }
              ]
              ++ lib.optional (cfg.services.doh.nodes != [ ]) {
                DOH = {
                  icon = "sh-bind-9";
                  href = "${proxiedServicesScheme}://doh.${cfg.domain}";
                  description = "Dns Over HTTPS";
                };
              };
            }
          ];
          widgets = [
            {
              datetime = {
                text_size = "xl"; # available: 4xl, 3xl, 2xl, xl, md, sm, xs
                locale = "it";
                format = {
                  day = "2-digit";
                  month = "2-digit";
                  year = "numeric";
                  hour = "2-digit";
                  minute = "2-digit";
                  hourCycle = "h23";
                };
              };
            }
            {
              search = lib.mkIf (cfg.services.searx.nodes != [ ]) {
                provider = "custom";
                url = "${proxiedServicesScheme}://${builtins.head cfg.services.searx.vhost}.${cfg.domain}/search?q=";
              };
            }
          ];
        };
      };
    };

    tls = {
      mode = "acme";
      acme = {
        server = "le-production";
        dnsProvider = "cloudflare";
        dnsResolver = "1.1.1.1:53";
        environmentFile = config.sops.templates."cloudflare-dns".path;
      };
    };

    landingPage.redirect = "${proxiedServicesScheme}://${builtins.head cfg.services.homepage.vhost}.${cfg.domain}";
  };

  sops.secrets =
    let
      mkSecret = name: {
        format = "yaml";
        sopsFile = ../../secrets/homelab/general.yaml;
        key = name;
      };
    in
    {
      searx-secret = mkSecret "searx-secret";
      pr-tracker-gh-token = mkSecret "pr-tracker-gh-token";
      cf-dns-api-token = mkSecret "cf-dns-api-token";
      telegram-id = mkSecret "telegram-id";
      telegram-token = mkSecret "telegram-token";
    };
  sops.templates."searx-secret".content = ''
    SEARX_SECRET_KEY="${config.sops.placeholder.searx-secret}"
  '';
  sops.templates."cloudflare-dns".content = ''
    CLOUDFLARE_DNS_API_TOKEN="${config.sops.placeholder.cf-dns-api-token}"
  '';
  sops.templates.gatus.content = ''
    TELEGRAM_ID="${config.sops.placeholder.telegram-id}"
    TELEGRAM_TOKEN="${config.sops.placeholder.telegram-token}"
  '';
}
