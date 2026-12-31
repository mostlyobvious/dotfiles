{
  config,
  lib,
  pkgs,
  ...
}:

let
  stateDir = "${config.xdg.stateHome}/otel-collector";
  guardDir = "${config.home.homeDirectory}/.local/state/agent-guard";
  guardLog = file: event: extraOperators: {
    include = [ "${guardDir}/${file}" ];
    start_at = "beginning";
    storage = "file_storage";
    operators = [
      {
        type = "json_parser";
        timestamp = {
          parse_from = "attributes.at";
          layout_type = "epoch";
          layout = "s";
        };
      }
    ]
    ++ extraOperators
    ++ [
      {
        type = "copy";
        "if" = "attributes.harness != nil";
        from = "attributes.harness";
        to = ''resource["agent.harness"]'';
      }
      {
        type = "add";
        field = "body";
        value = event;
      }
    ];
  };
  collectorConfig = (pkgs.formats.yaml { }).generate "otel-collector.yaml" {
    extensions.file_storage.directory = "${stateDir}/storage";

    receivers.otlp.protocols = {
      grpc.endpoint = "127.0.0.1:4317";
      http.endpoint = "127.0.0.1:4318";
    };
    receivers."filelog/cold_reads" = guardLog "cold-reads.jsonl" "agent_guard.cold_read" [ ];
    receivers."filelog/blocks" = guardLog "blocks.jsonl" "agent_guard.block" [
      {
        type = "filter";
        expr = "attributes.reply != nil";
      }
    ];

    exporters.clickhouse = {
      endpoint = "tcp://127.0.0.1:9000?dial_timeout=10s";
      database = "otel";
      ttl = "720h";
      sending_queue.batch = { };
    };

    service.extensions = [ "file_storage" ];
    service.pipelines = {
      logs = {
        receivers = [
          "otlp"
          "filelog/cold_reads"
          "filelog/blocks"
        ];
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
  home.sessionVariables.PI_LOCAL_OTEL = "1";
  programs.claude-code.settings.env.OTEL_RESOURCE_ATTRIBUTES = "agent.harness=claude";

  home.activation.otelCollectorState = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    mkdir -p ${lib.escapeShellArg "${stateDir}/storage"}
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
      StandardOutPath = "${stateDir}/collector.log";
      StandardErrorPath = "${stateDir}/collector.log";
    };
  };
}
