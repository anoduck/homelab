---
title: Idempotent Monitoring Role
date: "{{date}}"
tags:
  - ansible
  - role
  - monitoring
---
![Monitoring Demo](alert-demo.gif)

Here is where to put a write up regarding the monitoring role.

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
