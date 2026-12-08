{
  config,
  lib,
  pkgs,
  ...
}:

let
  stateDir = "${config.xdg.stateHome}/otel-collector";
  collectorConfig = (pkgs.formats.yaml { }).generate "otel-collector.yaml" {
    receivers.otlp.protocols = {
      grpc.endpoint = "127.0.0.1:4317";
      http.endpoint = "127.0.0.1:4318";
    };

    exporters.clickhouse = {
      endpoint = "tcp://127.0.0.1:9000?dial_timeout=10s";
      database = "otel";
      ttl = "720h";
      sending_queue.batch = { };
    };

    service.pipelines = {
      logs = {
        receivers = [ "otlp" ];
        exporters = [ "clickhouse" ];
      };
      metrics = {
        receivers = [ "otlp" ];
        exporters = [ "clickhouse" ];
      };
      traces = {
        receivers = [ "otlp" ];
        exporters = [ "clickhouse" ];
      };
    };
  };
in
{
  home.packages = [ pkgs.opentelemetry-collector-contrib ];

  home.activation.otelCollectorState = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    mkdir -p ${lib.escapeShellArg stateDir}
  '';

  launchd.agents.otel-collector = {
    enable = true;
    domain = "user";
    config = {
      ProgramArguments = [
        "${pkgs.opentelemetry-collector-contrib}/bin/otelcol-contrib"
        "--config=${collectorConfig}"
      ];
      KeepAlive = true;
      RunAtLoad = true;
      StandardOutPath = "${stateDir}/collector.log";
      StandardErrorPath = "${stateDir}/collector.log";
      ThrottleInterval = 10;
    };
  };
}
