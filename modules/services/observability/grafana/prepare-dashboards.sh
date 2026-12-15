#!/usr/bin/env bash
# Nix runCommand supplies the dashboard paths and output directory.
# shellcheck disable=SC2154

mkdir -p "$out"

# Sanitize the json data sources since different dashboards use different names.
# When adding a new dashboard, make sure to curl the json and check for datasource.uid.
# Add the data source name for sanitization if not present.
install_dash() {
  # Match Grafana's literal datasource placeholders.
  # shellcheck disable=SC2016
  sed -e 's/${DS_PROMETHEUS-DNTG}/prometheus/g' \
      -e 's/${DS_PROMETHEUS}/prometheus/g' \
      -e 's/${ds_prometheus}/prometheus/g' \
  "$1" > "$out/$2"
}

install_dash "$crowdsecDashboard" "crowdsec-dashboard.json"
install_dash "$libvirtExporterDashboard" "libvirt-exporter.json"
install_dash "$nginxExporterDashboard" "nginx-exporter.json"
install_dash "$nodeExporterDashboard" "node-exporter.json"
install_dash "$podmanExporterDashboard" "podman-exporter.json"
install_dash "$resticExporterDashboard" "restic-exporter.json"
install_dash "$smartdExporterDashboard" "smartd-exporter.json"
install_dash "$wireguardExporterDashboard" "wireguard-exporter.json"
jq '
  def request_panel($id; $title; $x; $y; $expr; $legend):
    {
      id: $id,
      title: $title,
      type: "timeseries",
      datasource: {type: "loki", uid: "loki"},
      gridPos: {x: $x, y: $y, w: 12, h: 9},
      fieldConfig: {defaults: {min: 0, decimals: 0}, overrides: []},
      targets: [{refId: "A", queryType: "range", expr: $expr, legendFormat: $legend}]
    };

  (.templating.list[] | select(.name == "instance")) |= . + {
    name: "host",
    label: "Host",
    datasource: {type: "prometheus", uid: "prometheus"},
    definition: "label_values(nginx_up, hostname)",
    query: "label_values(nginx_up, hostname)",
    options: [],
    hide: 0,
    sort: 1,
    skipUrlSync: false,
    allValue: ".*",
    current: {selected: true, text: "All", value: "$__all"}
  }
  | (.panels[] | select(.title == "NGINX Status for $instance")).title = "NGINX Status"
  | (.panels[].targets[]? | .expr) |= (
      sub("instance=~\"\\$instance\""; "hostname=~\"${host:regex}\"")
      | sub("(?<metric>nginx_[a-z_]+)\\[5m\\]"; "\(.metric){hostname=~\"${host:regex}\"}[5m]")
    )
  | ([.panels[].gridPos | .y + .h] | max) as $y
  | ([.panels[].id] | max + 1) as $id
  | "{job=\"nginx-access\", host=~\"${host:regex}\"} | json | __error__=\"\"" as $requests
  | .panels += [
      {
        id: $id,
        title: "Request issues",
        type: "row",
        collapsed: false,
        gridPos: {x: 0, y: $y, w: 24, h: 1},
        panels: []
      },
      request_panel(
        $id + 1; "5xx responses"; 0; $y + 1;
        "sum by (host, vhost, status) (count_over_time(\($requests) | status =~ \"5[0-9][0-9]\" [$__interval]))";
        "{{host}} / {{vhost}} / {{status}}"
      ),
      request_panel(
        $id + 2; "Slow requests (≥1 s)"; 12; $y + 1;
        "sum by (host, vhost) (count_over_time(\($requests) | slow = \"1\" [$__interval]))";
        "{{host}} / {{vhost}}"
      )
    ]
' "$out/nginx-exporter.json" > "$out/nginx-exporter.json.tmp"
mv "$out/nginx-exporter.json.tmp" "$out/nginx-exporter.json"
cp "$systemdLogsDashboard" "$out/systemd-logs.json"
