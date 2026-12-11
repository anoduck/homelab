---
title: Idempotent Monitoring Role
date: "{{date}}"
tags:
  - ansible
  - role
  - monitoring
---

> [!INFO] Repository
> [Ansible Hardened](https://github.com/anoduck/ansible-hardened-alpine)

Below is a screen clipping of the grafana monitor. It shows the `node-exporter` service going offline and back online again. This was intentionally done to test the monitoring service.

![Monitoring Demo](alert-demo.gif)


## Setting up the monitoring role

The distinguishing feature of configuring a monitoring role in ansible is not distribution agnosticism, but the ansible templates that provide the configuration to setup monitoring. These templates are written using jinja templating syntax, which has a big following in the python community. Ansible processes these templates and places the resulting configuration file in the target system for use by the intended service.

Regardless, the monitoring role takes on a similar directory structure to the hardening role. The most significant difference is the addition of the `roles/monitoring/templates` directory.

```bash
roles/monitoring
|-- defaults
|   `-- main.yml
|-- handlers
|   `-- main.yml
|-- meta
|   `-- main.yml
|-- tasks
|   |-- main.yml
|   |-- packages-Alpine.yml
|   `-- packages-Debian.yml
|-- templates
|   |-- alertmanager
|   |   `-- alertmanager.yml.j2
|   |-- grafana
|   |   |-- dashboard-provider.yaml.j2
|   |   |-- dashboards
|   |   |   |-- cpu-memory-disk.json.j2
|   |   |   |-- network.json.j2
|   |   |   `-- services.json.j2
|   |   `-- datasource.yaml.j2
|   `-- prometheus
|       |-- alert_rules.yml.j2
|       `-- prometheus.yml.j2
`-- vars
    |-- Alpine.yml
    `-- Debian.yml

10 directories, 16 files
```
### Meta
One thing done differently in this role, which was not done in the hardening role, is the creation of a meta file. To quote the AI authority the meta file does the following.

>The meta file holds metadata about a role (galaxy_info: author, description, license, minimum Ansible version, supported platforms, and tags) that Ansible Galaxy and ansible-lint read. It also lists any dependencies — other roles Ansible should automatically run before this one. ~ Grok

```yaml
---
galaxy_info:
  author: anoduck
  description: Prometheus, Alertmanager, node_exporter, and Grafana on Alpine Linux
  license: MIT
  min_ansible_version: "2.15"
  platforms:
    - name: Alpine
      versions:
        - all
  galaxy_tags:
    - monitoring
    - prometheus
    - grafana
    - alpine

dependencies: []
```

### Defaults

Just like in our hardening role, the `roles/monitoring/defaults/main.yml` file will hold the default variables that are distribution agnostic.

```yaml
---
# --------------------------------------------------------- monitoring --
node_exporter_package: prometheus-node-exporter    # verify name for your release
alertmanager_package: alertmanager      # verify name for your release
prometheus_port: 9090
alertmanager_port: 9093
grafana_port: 3000
# Where node_exporter listens (bind to loopback so the firewall config
# alone decides exposure — it stays unreachable from the WAN zone).
node_exporter_web_listen: "127.0.0.1:9100"

# CHANGE THESE — ideally via Ansible Vault, e.g.:
#   ansible-vault encrypt_string 's3cret' --name 'grafana_admin_password'
#   ansible-vault encrypt_string 's3cret' --name 'smtp_auth_password'
grafana_admin_password: "change-me-immediately"

# --------------------------------------------------------- alerting --
# SMTP relay used by Alertmanager for the email receiver.
smtp_smarthost: "smtp.example.org:587"
smtp_from: "alertmanager@example.org"
smtp_auth_username: "alertmanager@example.org"
smtp_auth_password: "change-me-immediately"

# Who receives the InstanceDown email alerts (comma-separated list).
alert_email_to: "ops@example.com"

# Webhook receiver — accepts any POST-alert HTTP endpoint: Slack
# (https://hooks.slack.com/services/XXX/YYY/ZZZ), Discord, Mattermost,
# PagerDuty-compatible gateways, or your own service.
webhook_url: "http://hooks.internal.example.com/alerts"

# Routing behaviour.
alert_group_wait: 30s         # collect alerts this long before sending
alert_group_interval: 5m      # min delay between grouped notifications
alert_repeat_interval: 4h     # resend the same ongoing alert after this
# Grace period the target must be down before the alert fires — avoids
# flapping noise from short blips.
alert_for_duration: 2m

```
### Variable Files
Variables which are distribution specific will be stored in the respective variable file `roles/monitoring/vars/Alpine.yml` and `roles/monitoring/vars/Debian.yml`. 

#### Alpine Variables
```yaml
---
monitoring_packages:
  - prometheus
  - prometheus-node-exporter
  - alertmanager
  - grafana
monitoring_node_exporter_service: node-exporter
monitoring_alertmanager_service: alertmanager
monitoring_grafana_service: grafana
monitoring_alertmanager_config: /etc/alertmanager/alertmanager.yml
monitoring_alertmanager_args_file: /etc/conf.d/alertmanager
monitoring_alertmanager_args_var: alertmanager_args
monitoring_node_exporter_args_file: /etc/conf.d/node-exporter
monitoring_grafana_ini: /etc/grafana.ini
monitoring_grafana_provisioning: /var/lib/grafana/provisioning
```
#### Debian Variables
```yaml
---
monitoring_packages:
  - prometheus
  - prometheus-node-exporter
  - prometheus-alertmanager
  - grafana
monitoring_node_exporter_service: prometheus-node-exporter
monitoring_alertmanager_service: prometheus-alertmanager
monitoring_grafana_service: grafana-server
monitoring_alertmanager_config: /etc/prometheus/alertmanager.yml
monitoring_alertmanager_args_file: /etc/default/prometheus-alertmanager
monitoring_alertmanager_args_var: ARGS
monitoring_node_exporter_args_file: /etc/default/prometheus-node-exporter
monitoring_grafana_ini: /etc/grafana/grafana.ini
monitoring_grafana_provisioning: /etc/grafana/provisioning
```
### Handlers
Handlers will be the same regardless of distribution.
```yaml
---
- name: Restart node-exporter
  ansible.builtin.service:
    name: "{{ monitoring_node_exporter_service }}"
    state: restarted

- name: Restart alertmanager
  ansible.builtin.service:
    name: "{{ monitoring_alertmanager_service }}"
    state: restarted

- name: Restart prometheus
  ansible.builtin.service:
    name: prometheus
    state: restarted

- name: Restart grafana
  ansible.builtin.service:
    name: "{{ monitoring_grafana_service }}"
    state: restarted
```
### Tasks
Since the tasks needed setup monitoring do not require an additional step, as when we needed to install the firewall technology in the hardening role, we can place distribution agnostic tasks directly in the `roles/monitoring/tasks/main.yml` file. 

The first block in this file tells ansible to:
1. Refuse to deploy placeholder secrets.
2. Load OS specific variables.
3. Install OS specific packages.
4. Process the remaining tasks in this file.

```yaml
---
# Flow Control
- name: Refuse to deploy placeholder secrets
  ansible.builtin.assert:
    that:
      - grafana_admin_password != "change-me-immediately"
      - smtp_auth_password != "change-me-immediately"
    fail_msg: "Set the secrets in group_vars/all/vault.yml"
    quiet: true
  no_log: true
  tags: ["always"]

- name: Load OS-specific variables
  ansible.builtin.include_vars: "{{ ansible_os_family }}.yml"
  tags: ["always"]

- name: Install monitoring packages
  ansible.builtin.include_tasks: "packages-{{ ansible_os_family }}.yml"
  tags: ["packages"]

  # ==========================================================================
  # 6. Alertmanager — email + webhook delivery for `up == 0`
  # ==========================================================================
    # Alertmanager is deployed BEFORE prometheus.yml references it, so the
    # first Prometheus start already has the alerting pipeline wired up.
    # It listens on :9093 internally; the firewall never exposes it (email
    # and webhook delivery happen OUTBOUND, which awall allows).
- name: Configure Alertmanager
  ansible.builtin.template:
    src: alertmanager/alertmanager.yml.j2
    dest: "{{ monitoring_alertmanager_config }}"
    mode: "0640"
    owner: prometheus
    group: prometheus
    validate: amtool check-config %s

  no_log: true   # smtp_auth_password is inlined into the template
  notify: Restart alertmanager
  tags: ["alerting"]

- name: Disable Alertmanager clustering (single node)
  ansible.builtin.lineinfile:
    path: "{{ monitoring_alertmanager_args_file }}"
    regexp: '^{{ monitoring_alertmanager_args_var }}='
    line: '{{ monitoring_alertmanager_args_var }}="--cluster.listen-address="'
    mode: "0644"
  notify: Restart alertmanager
  tags: ["alerting"]

- name: Enable and start alertmanager
  ansible.builtin.service:
    name: "{{ monitoring_alertmanager_service }}"
    state: started
    enabled: true
  tags: ["alerting"]
# ==========================================================================
# 7. Prometheus
# ==========================================================================
# alert_rules.yml mixes Go templates ({{ $labels.* }}) with Jinja vars.
# ONLY the Go-template lines sit inside {% raw %}; the `for:` durations
# stay outside so Ansible expands them (otherwise Prometheus would see
# a literal "{{ var }}" and reject the rules file).
- name: Deploy Prometheus alert rules
  ansible.builtin.template:
    src: prometheus/alert_rules.yml.j2
    dest: /etc/prometheus/alert_rules.yml
    mode: "0644"
    owner: prometheus
    group: prometheus
    validate: promtool check rules %s

  notify: Restart prometheus
  tags: ["prometheus", "alerting"]

- name: Configure Prometheus scrape jobs + alerting
  ansible.builtin.template:
    src: prometheus/prometheus.yml.j2
    dest: /etc/prometheus/prometheus.yml
    mode: "0644"
    owner: prometheus
    group: prometheus
    validate: promtool check config %s

  notify: Restart prometheus
  tags: ["prometheus"]

- name: Enable and start prometheus
  ansible.builtin.service:
    name: prometheus
    state: started
    enabled: true
  tags: ["prometheus"]

# ==========================================================================
# 8. node_exporter
# ==========================================================================
# Bind node_exporter to loopback: Prometheus scrapes it locally, and the
# WAN firewall never needs to open :9100. Add a config drop-in only if
# the OpenRC service supports it; otherwise it uses the package default
# (all interfaces on :9100, which awall still blocks from the WAN zone).
- name: Pin node_exporter listener (best effort)
  ansible.builtin.copy:
    dest: "{{ monitoring_node_exporter_args_file }}"
    mode: "0644"
    owner: root
    group: root
    content: |
      # Managed by Ansible
      ARGS="--web.listen-address={{ node_exporter_web_listen }}"
  notify: Restart node-exporter
  tags: ["node_exporter"]

- name: Enable and start node_exporter
  ansible.builtin.service:
    name: "{{ monitoring_node_exporter_service }}"
    state: started
    enabled: true
  tags: ["node_exporter"]

# ==========================================================================
# 9. Grafana — provisioned datasource, dashboards, service
# ==========================================================================
- name: Create Grafana provisioning directories
  ansible.builtin.file:
    path: "{{ item }}"
    state: directory
    mode: "0755"
    owner: root
    group: grafana
  loop:
    - "{{ monitoring_grafana_provisioning }}/datasources"
    - "{{ monitoring_grafana_provisioning }}/dashboards"
    - /var/lib/grafana/dashboards
  tags: ["grafana"]

- name: Provision Prometheus datasource
  ansible.builtin.template:
    src: grafana/datasource.yaml.j2
    dest: "{{ monitoring_grafana_provisioning }}/datasources/prometheus.yaml"
    mode: "0644"
    owner: root
    group: grafana

  notify: Restart grafana
  tags: ["grafana"]

- name: Provision dashboard provider
  ansible.builtin.template:
    src: grafana/dashboard-provider.yaml.j2
    dest: "{{ monitoring_grafana_provisioning }}/dashboards/ansible.yaml"
    mode: "0644"
    owner: root
    group: grafana

  notify: Restart grafana
  tags: ["grafana"]

# ---------------------------------------------------------------------
# Dashboard 1: CPU / memory / disk
# ---------------------------------------------------------------------
- name: Deploy dashboard
  ansible.builtin.template:
    src: grafana/dashboards/cpu-memory-disk.json.j2
    dest: /var/lib/grafana/dashboards/cpu-memory-disk.json
    mode: "0644"
    owner: grafana
    group: grafana

  notify: Restart grafana
  tags: ["grafana", "dashboards"]

# ---------------------------------------------------------------------
# Dashboard 2: Network
# ---------------------------------------------------------------------
- name: Deploy dashboard — Network
  ansible.builtin.template:
    src: grafana/dashboards/network.json.j2
    dest: /var/lib/grafana/dashboards/network.json
    mode: "0644"
    owner: grafana
    group: grafana

  notify: Restart grafana
  tags: ["grafana", "dashboards"]

# ---------------------------------------------------------------------
# Dashboard 3: Services (scrape health of the local stack)
# ---------------------------------------------------------------------
- name: Deploy dashboard — Services
  ansible.builtin.template:
    src: grafana/dashboards/services.json.j2
    dest: /var/lib/grafana/dashboards/services.json
    mode: "0644"
    owner: grafana
    group: grafana

  notify: Restart grafana
  tags: ["grafana", "dashboards"]

# Applies on Grafana's FIRST database initialisation only; after that,
# the admin password is changed through the UI. Put the secret in
# Ansible Vault rather than plaintext vars.
- name: Set Grafana admin password
  community.general.ini_file:
    path: "{{ monitoring_grafana_ini }}"
    section: security
    option: admin_password
    value: "{{ grafana_admin_password }}"
    mode: "0640"
    owner: root
    group: grafana
  no_log: true
  notify: Restart grafana
  tags: ["grafana"]

- name: Enable and start grafana
  ansible.builtin.service:
    name: "{{ monitoring_grafana_service }}"
    state: started
    enabled: true
  tags: ["grafana"]

```


> [!INFO] Distribution Task Files
> Both the Alpine and Debian task files primarily deal with installing the monitoring packages through their respective packaging systems.

#### Alpine Tasks

Alpine uses `apk` package manager, which support for is provided in the `community.general.apk` module.
```yaml
---
- name: Monitoring packages
  community.general.apk:
    name: "{{ monitoring_packages }}"
    state: present

```
#### Debian Tasks

Debian adds the Grafana package repository and installs Grafana from there. Support for `apt` is builtin to ansible.
```yaml
---
- name: Grafana APT signing key
  ansible.builtin.get_url:
    url: https://apt.grafana.com/gpg.key
    dest: /etc/apt/keyrings/grafana.asc
    mode: "0644"

- name: Grafana APT repository
  ansible.builtin.apt_repository:
    repo: "deb [signed-by=/etc/apt/keyrings/grafana.asc] https://apt.grafana.com stable main"
    filename: grafana
    state: present

- name: Monitoring packages
  ansible.builtin.apt:
    name: "{{ monitoring_packages }}"
    state: present
    update_cache: true

```
### Templates

As stated earlier, the big feature of setting up a monitoring role is the templates to configure monitoring. Which, to be utterly redundant, are written in Jinja templating language. Meaning they use a lot of `"{{ Braces }}"`.

#### Alertmanager
```yaml
# Managed by Ansible
global:
  smtp_smarthost: "{{ smtp_smarthost }}"
  smtp_from: "{{ smtp_from }}"
  smtp_auth_username: "{{ smtp_auth_username }}"
  smtp_auth_password: "{{ smtp_auth_password }}"

route:
  receiver: team
  group_by: ["alertname"]
  group_wait: {{ alert_group_wait }}
  group_interval: {{ alert_group_interval }}
  repeat_interval: {{ alert_repeat_interval }}

receivers:
  # One receiver fans out to BOTH channels (email + webhook).
  # Trim either side to taste.
  - name: team
    email_configs:
      - to: "{{ alert_email_to }}"
        headers:
          Subject: '[ALPINE-MON] {{ "{{" }} .GroupLabels.alertname {{ "}}" }} — {{ "{{" }} .CommonAnnotations.summary {{ "}}" }}'
        send_resolved: true
    webhook_configs:
      - url: "{{ webhook_url }}"
        send_resolved: true

# Optional per-severity routing — extend `route.routes`:
# routes:
#   - receiver: pagerduty-bridge
#     matchers: [ severity = "page" ]

```
#### Prometheus

Prometheus uses two templates:
1. Alert Rules
2. Prometheus' Configuration

##### Alert_rules
```yaml
# Managed by Ansible
groups:
  - name: availability
    rules:
      - alert: InstanceDown
        expr: up == 0
        for: {{ alert_for_duration }}
        labels:
          severity: critical
        annotations:
          {% raw %}
          summary: "Scrape target {{ $labels.job }} is down"
          description: >-
            {{ $labels.instance }} (job {{ $labels.job }}) has been
            unreachable for more than {% endraw %} {{ alert_for_duration }}.

      - alert: ScrapeReturnNoSamples
        expr: up == 1 and scrape_samples_scraped == 0
        for: 10m
        labels:
          severity: warning
        annotations:
          {% raw %}
          summary: "{{ $labels.job }} on {{ $labels.instance }} returns no samples"
          description: >-
            The target responds but exports no metrics — exporter
            may be broken or misconfigured.
          {% endraw %}

```
##### Prometheus Config
```yaml
# Managed by Ansible
global:
  scrape_interval: 15s
  evaluation_interval: 15s

rule_files:
  - /etc/prometheus/alert_rules.yml

alerting:
  alertmanagers:
    - static_configs:
        - targets: ["localhost:{{ alertmanager_port }}"]

scrape_configs:
  - job_name: "prometheus"
    static_configs:
      - targets: ["localhost:{{ prometheus_port }}"]

  - job_name: "node"
    static_configs:
      - targets: ["{{ node_exporter_web_listen }}"]

  - job_name: "grafana"
    static_configs:
      - targets: ["localhost:{{ grafana_port }}"]
    metrics_path: "/metrics"

  - job_name: "alertmanager"
    static_configs:
      - targets: ["localhost:{{ alertmanager_port }}"]

```
#### Grafana

Grafana uses three types of templates:
1. Dashboard Provider
2. Datasources
3. Dashboard
##### Dashboard Provider
```yaml
# Managed by Ansible
apiVersion: 1
providers:
  - name: ansible-managed
    orgId: 1
    folder: "Host Monitoring"
    type: file
    disableDeletion: true
    updateIntervalSeconds: 30
    allowUiUpdates: false
    options:
      path: /var/lib/grafana/dashboards

```
##### Datasources
```yaml
# Managed by Ansible
apiVersion: 1
datasources:
  - name: Prometheus
    type: prometheus
    uid: prometheus
    access: proxy
    url: http://localhost:{{ prometheus_port }}
    isDefault: true
    editable: false

```
##### Dashboards

Grafana is configured to have three dashboards to monitor load and services:
1. CPU-Memory-Disk
2. Network
3. Services

###### CPU-Memory-Disk Dashboard

```json
{
  "title": "CPU / Memory / Disk",
  "uid": "cpu-mem-disk",
  "tags": ["ansible", "node"],
  "timezone": "browser",
  "schemaVersion": 39,
  "refresh": "30s",
  "time": { "from": "now-6h", "to": "now" },
  "panels": [
    {
      "id": 1, "type": "timeseries", "title": "CPU usage (%)",
      "gridPos": { "x": 0, "y": 0, "w": 12, "h": 8 },
      "datasource": { "type": "prometheus", "uid": "prometheus" },
      "targets": [{ "refId": "A", "expr": "100 - avg(rate(node_cpu_seconds_total{mode=\"idle\"}[5m])) * 100", "legendFormat": "cpu" }],
      "fieldConfig": { "defaults": { "unit": "percent", "max": 100 }, "overrides": [] }
    },
    {
      "id": 2, "type": "timeseries", "title": "Memory used (%)",
      "gridPos": { "x": 12, "y": 0, "w": 12, "h": 8 },
      "datasource": { "type": "prometheus", "uid": "prometheus" },
      "targets": [{ "refId": "A", "expr": "100 * (1 - node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes)", "legendFormat": "mem" }],
      "fieldConfig": { "defaults": { "unit": "percent", "max": 100 }, "overrides": [] }
    },
    {
      "id": 3, "type": "timeseries", "title": "Load average",
      "gridPos": { "x": 0, "y": 8, "w": 12, "h": 8 },
      "datasource": { "type": "prometheus", "uid": "prometheus" },
      "targets": [
        { "refId": "A", "expr": "node_load1", "legendFormat": "1m" },
        { "refId": "B", "expr": "node_load5", "legendFormat": "5m" },
        { "refId": "C", "expr": "node_load15", "legendFormat": "15m" }
      ],
      "fieldConfig": { "defaults": {}, "overrides": [] }
    },
    {
      "id": 4, "type": "timeseries", "title": "Disk usage (%) — non-tmpfs",
      "gridPos": { "x": 12, "y": 8, "w": 12, "h": 8 },
      "datasource": { "type": "prometheus", "uid": "prometheus" },
      "targets": [{ "refId": "A", "expr": "100 * (1 - node_filesystem_avail_bytes{fstype!~\"tmpfs|overlay|squashfs\"} / node_filesystem_size_bytes{fstype!~\"tmpfs|overlay|squashfs\"})", "legendFormat": "{{ '{{device}}' }}" }],
      "fieldConfig": { "defaults": { "unit": "percent", "max": 100 }, "overrides": [] }
    },
    {
      "id": 5, "type": "timeseries", "title": "Disk I/O (bytes/s)",
      "gridPos": { "x": 0, "y": 16, "w": 24, "h": 8 },
      "datasource": { "type": "prometheus", "uid": "prometheus" },
      "targets": [
        { "refId": "A", "expr": "rate(node_disk_read_bytes_total[5m])", "legendFormat": "read {{ '{{device}}' }}" },
        { "refId": "B", "expr": "rate(node_disk_written_bytes_total[5m])", "legendFormat": "write {{ '{{device}}' }}" }
      ],
      "fieldConfig": { "defaults": { "unit": "Bps" }, "overrides": [] }
    }
  ]
}

```

###### Network Dashboard

```json
{
  "title": "Network",
  "uid": "network",
  "tags": ["ansible", "node"],
  "timezone": "browser",
  "schemaVersion": 39,
  "refresh": "30s",
  "time": { "from": "now-6h", "to": "now" },
  "panels": [
    {
      "id": 1, "type": "timeseries", "title": "Inbound traffic (bits/s)",
      "gridPos": { "x": 0, "y": 0, "w": 12, "h": 8 },
      "datasource": { "type": "prometheus", "uid": "prometheus" },
      "targets": [{ "refId": "A", "expr": "rate(node_network_receive_bytes_total{device!=\"lo\"}[5m]) * 8", "legendFormat": "{{ '{{device}}' }}" }],
      "fieldConfig": { "defaults": { "unit": "bps" }, "overrides": [] }
    },
    {
      "id": 2, "type": "timeseries", "title": "Outbound traffic (bits/s)",
      "gridPos": { "x": 12, "y": 0, "w": 12, "h": 8 },
      "datasource": { "type": "prometheus", "uid": "prometheus" },
      "targets": [{ "refId": "A", "expr": "rate(node_network_transmit_bytes_total{device!=\"lo\"}[5m]) * 8", "legendFormat": "{{ '{{device}}' }}" }],
      "fieldConfig": { "defaults": { "unit": "bps" }, "overrides": [] }
    },
    {
      "id": 3, "type": "timeseries", "title": "Errors + drops (packets/s)",
      "gridPos": { "x": 0, "y": 8, "w": 12, "h": 8 },
      "datasource": { "type": "prometheus", "uid": "prometheus" },
      "targets": [
        { "refId": "A", "expr": "rate(node_network_receive_errs_total{device!=\"lo\"}[5m]) + rate(node_network_receive_drop_total{device!=\"lo\"}[5m])", "legendFormat": "rx {{ '{{device}}' }}" },
        { "refId": "B", "expr": "rate(node_network_transmit_errs_total{device!=\"lo\"}[5m]) + rate(node_network_transmit_drop_total{device!=\"lo\"}[5m])", "legendFormat": "tx {{ '{{device}}' }}" }
      ],
      "fieldConfig": { "defaults": {}, "overrides": [] }
    },
    {
      "id": 4, "type": "timeseries", "title": "Established TCP connections",
      "gridPos": { "x": 12, "y": 8, "w": 12, "h": 8 },
      "datasource": { "type": "prometheus", "uid": "prometheus" },
      "targets": [{ "refId": "A", "expr": "node_netstat_Tcp_CurrEstab", "legendFormat": "estab" }],
      "fieldConfig": { "defaults": {}, "overrides": [] }
    }
  ]
}

```
###### Services Dashboard
```json
{
  "title": "Services",
  "uid": "services",
  "tags": ["ansible", "services"],
  "timezone": "browser",
  "schemaVersion": 39,
  "refresh": "30s",
  "time": { "from": "now-6h", "to": "now" },
  "panels": [
    {
      "id": 1, "type": "stat", "title": "Target health (1 = up)",
      "gridPos": { "x": 0, "y": 0, "w": 24, "h": 5 },
      "datasource": { "type": "prometheus", "uid": "prometheus" },
      "targets": [{ "refId": "A", "expr": "up", "legendFormat": "{{ '{{job}}' }}" }],
      "fieldConfig": {
        "defaults": {
          "mappings": [
            { "type": "value", "options": { "0": { "text": "DOWN", "color": "red" }, "1": { "text": "UP", "color": "green" } } }
          ],
          "thresholds": { "mode": "absolute", "steps": [ { "color": "red", "value": null }, { "color": "green", "value": 1 } ] }
        },
        "overrides": []
      }
    },
    {
      "id": 2, "type": "timeseries", "title": "Target availability over time",
      "gridPos": { "x": 0, "y": 5, "w": 12, "h": 8 },
      "datasource": { "type": "prometheus", "uid": "prometheus" },
      "targets": [{ "refId": "A", "expr": "up", "legendFormat": "{{ '{{job}}' }}" }],
      "fieldConfig": { "defaults": { "min": 0, "max": 1 }, "overrides": [] }
    },
    {
      "id": 3, "type": "timeseries", "title": "Scrape duration (s)",
      "gridPos": { "x": 12, "y": 5, "w": 12, "h": 8 },
      "datasource": { "type": "prometheus", "uid": "prometheus" },
      "targets": [{ "refId": "A", "expr": "scrape_duration_seconds", "legendFormat": "{{ '{{job}}' }}" }],
      "fieldConfig": { "defaults": { "unit": "s" }, "overrides": [] }
    },
    {
      "id": 4, "type": "timeseries", "title": "Healthy targets (count)",
      "gridPos": { "x": 0, "y": 13, "w": 24, "h": 7 },
      "datasource": { "type": "prometheus", "uid": "prometheus" },
      "targets": [{ "refId": "A", "expr": "sum(up == 1)", "legendFormat": "healthy" }],
      "fieldConfig": { "defaults": {}, "overrides": [] }
    }
  ]
}

```
