{
  config,
  lib,
  pkgs,
  ...
}:

let
  stateDir = "${config.xdg.stateHome}/clickhouse";
  packageConfig = builtins.readFile "${pkgs.clickhouse}/etc/clickhouse-server/config.xml";
  serverConfig = pkgs.writeText "clickhouse-server.xml" (
    lib.replaceStrings
      [
        "/var/lib/clickhouse/"
        "<path>users.xml</path>"
      ]
      [
        "${stateDir}/"
        "<path>${pkgs.clickhouse}/etc/clickhouse-server/users.xml</path>"
      ]
      packageConfig
  );
in
{
  home.packages = [ pkgs.clickhouse ];

  home.activation.clickhouseState = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    mkdir -p ${lib.escapeShellArg stateDir}
  '';

  launchd.agents.clickhouse = {
    enable = true;
    domain = "user";
    config = {
      ProgramArguments = [
        "${pkgs.clickhouse}/bin/clickhouse"
        "server"
        "--config-file=${serverConfig}"
      ];
      KeepAlive = true;
      RunAtLoad = true;
      StandardOutPath = "${stateDir}/server.log";
      StandardErrorPath = "${stateDir}/server.log";
      ThrottleInterval = 10;
    };
  };
}
