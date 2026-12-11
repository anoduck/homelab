---
title: Idempotent and Distro Agnostic Hardening Role
date: "{{date}}"
tags:
  - ansible
  - hardened
  - role
  - debian
  - alpine
---

> [!NOTE] Repository
> [Hardened Repository](https://github.com/anoduck/ansible-hardened-alpine)

To create a distribution agnostic role in ansible, we first started with an ansible playbook for hardening a Linux system which targeted Alpine Linux. The playbook was then broken down into relevant sections to create an ansible role. Then those sections were reconfigured with agnostic values which allowed the role to successfully be applied to both an Alpine and Debian based Linux Systems. 
```mermaid
---
title: Ansible Role Creation
---
graph LR
	harden[Alpine Hardened]
	extract@{ shape: tri, label: "Extract Role Sections" }
	alpine_role[Alpine Hardened Role]
	modify@{ shape: div-rect, label: "Modify for Distribution Agnostic" }
	hardened_role[Distro Agnostic Role]

	harden-->extract-->alpine_role-->modify-->hardened_role
```

The directory tree of our successfully completed hardening role was this:

```bash
roles/harden
|-- defaults
|   `-- main.yml
|-- handlers
|   `-- main.yml
|-- meta
|-- tasks
|   |-- Alpine.yml
|   |-- Debian.yml
|   |-- common.yml
|   |-- firewall-Alpine.yml
|   |-- firewall-Debian.yml
|   `-- main.yml
`-- vars
    |-- Alpine.yml
    `-- Debian.yml

5 directories, 10 files
```
### Defaults

Variables that applied to both distributions were stored in the defaults file located at `roles/harden/defaults/main.yml`. 

```yaml
# Shared default values across OSs

---
# roles/harden/defaults/main.yml
# Lowest-precedence values: override them in group_vars, host_vars, or the play.

# ------------------------------------------------------------------ SSH --
harden_ssh_port: 22
harden_ssh_permit_root_login: "prohibit-password"   # no | prohibit-password | yes

# Leave unset to keep OpenSSH's defaults; set them to pin algorithms.
# harden_ssh_ciphers: "chacha20-poly1305@openssh.com,aes256-gcm@openssh.com,aes256-ctr"
# harden_ssh_macs: "hmac-sha2-512-etm@openssh.com,hmac-sha2-256-etm@openssh.com"
# harden_ssh_kex_algorithms: "curve25519-sha256,curve25519-sha256@libssh.org"

# ---------------------------------------------------------------- shell --
harden_zsh_users:
  - root

# --------------------------------------------------------------- chrony --
harden_chrony_servers:
  - "0.pool.ntp.org iburst"
  - "1.pool.ntp.org iburst"
  - "2.pool.ntp.org iburst"
  - "3.pool.ntp.org iburst"

# ------------------------------------------------------------- firewall --
harden_firewall_enabled: true
harden_firewall_wan_iface: "{{ ansible_default_ipv4.interface | default('eth0') }}"
harden_firewall_allowed_tcp_ports: []    # e.g. [80, 443]; SSH is added automatically

# --------------------------------------------------------------- sysctl --
harden_sysctl_file: /etc/sysctl.d/99-hardening.conf
harden_sysctl:
  net.ipv4.ip_forward: 0
  net.ipv4.conf.all.accept_redirects: 0
  net.ipv4.conf.default.accept_redirects: 0
  net.ipv4.conf.all.send_redirects: 0
  net.ipv4.conf.all.accept_source_route: 0
  net.ipv4.conf.default.accept_source_route: 0
  net.ipv4.conf.all.log_martians: 1
  net.ipv4.icmp_echo_ignore_broadcasts: 1
  net.ipv4.tcp_syncookies: 1
  net.ipv6.conf.all.accept_redirects: 0
  net.ipv6.conf.default.accept_redirects: 0
  kernel.kptr_restrict: 2
  kernel.dmesg_restrict: 1
  fs.protected_symlinks: 1
  fs.protected_hardlinks: 1
  fs.protected_fifos: 1
  fs.protected_regular: 2

# --------------------------------------------------------------- sshd --
harden_ssh_tunnel_users: []

```
### Distribution Variables

Then variables which were distribution specific were kept in their respective variables file in `roles/harden/vars`. So, there was one for Alpine and one for Debian. Titled `Alpine.yml` and `Debian.yml` respectively.

The primary requirement for needing these distribution specific variable files, were the difference in package names, location paths, and the different firewall technologies employed.

#### Variables for Alpine:

```yaml
# Alpine Linux Vars File
---
# roles/harden/vars/Alpine.yml
# Facts about Alpine. These aren't settings, so don't override them.

harden_packages:
  - zsh
  - chrony
  - openssh
  - awall
  - iptables
  - ip6tables

# Services
harden_ssh_service: sshd
harden_chrony_service: chronyd
harden_firewall_services:     # enabled at boot so the awall rules persist
  - iptables
  - ip6tables

# Paths
harden_sshd_config: /etc/ssh/sshd_config
harden_chrony_conf: /etc/chrony/chrony.conf
harden_zsh_path: /bin/zsh

# awall
harden_awall_policy_dir: /etc/awall/optional
harden_awall_policy_file: 00-ansible-base.json

```
#### Variables for Debian:

```yaml
# Debian Linux Vars File
---
# roles/harden/vars/Debian.yml
harden_packages:
  - zsh
  - chrony
  - openssh-server
  - nftables

harden_ssh_service: ssh
harden_chrony_service: chrony
harden_firewall_services:
  - nftables

harden_sshd_config: /etc/ssh/sshd_config
harden_chrony_conf: /etc/chrony/chrony.conf
harden_zsh_path: /usr/bin/zsh

```
The handlers remained uniform across both distributions and were located in `roles/harden/handlers/main.yml`.

```yaml
---
# roles/harden/handlers/main.yml
- name: Restart sshd
  ansible.builtin.service:
    name: "{{ harden_ssh_service }}"     # sshd on Alpine, ssh on Debian
    state: restarted

- name: Restart chrony
  ansible.builtin.service:
    name: "{{ harden_chrony_service }}"  # chronyd on Alpine, chrony on Debian
    state: restarted

- name: Apply sysctl hardening
  ansible.builtin.command: "sysctl -p {{ harden_sysctl_file }}"
  changed_when: true

# Only Alpine tasks notify this one
- name: Reload nftables
  ansible.builtin.service:
    name: nftables
    state: reloaded

```
### Tasks

```mermaid
---
title: Managing Differencing Tasks
---
flowchart LR
    common@{ shape: doc, label: "Common: Distro Agnostic" }
    main@{ shape: lin-doc, label: "Main: Controls Task Flow" }
    Alpine[/Alpine Tasks/]
    Debian[/Debian Tasks/]
    Alpine_firewall[/ Alpine Firewall /]
    Debian_firewall[/ Debian Firewall /]
    Alpine_Vars@{ shape: diamond, label: "Alpine Vars" }
    Debian_Vars@{ shape: diamond, label: "Debian Vars" }
    stop(((Done)))

    main-->Alpine_Vars
    main-->Debian_Vars
    Alpine_Vars-->Alpine
    Debian_Vars-->Debian
    Alpine-->common
    Debian-->common
    common-->Alpine_firewall
    common-->Debian_firewall
    Alpine_firewall-->stop
    Debian_firewall-->stop
```
The `roles/harden/tasks/main.yml` file controls the order in which tasks are performed. From the flowchart above we can see:

1. Distribution variables are loaded first.
2. Distribution tasks are performed second.
3. Agnostic tasks are performed third.
4. Distribution Firewall tasks are performed last.

Placing firewall configuration last is not only an important practice to prevent system lock out, but it ensures the firewall technology used is actually installed on the system before attempting to configure it.

#### Main

The `roles/harden/tasks/main.yml` file controls the order in which tasks are performed during the playbook run.

```yaml
- name: Load OS-specific variables
  ansible.builtin.include_vars: "{{ ansible_os_family }}.yml"

- name: OS-specific preparation
  ansible.builtin.include_tasks: "{{ ansible_os_family }}.yml"

- name: Shared hardening
  ansible.builtin.import_tasks: common.yml

- name: OS-specific firewall
  ansible.builtin.include_tasks: "firewall-{{ ansible_os_family }}.yml"
  when: harden_firewall_enabled

```

#### Common

The `roles/harden/tasks/common.yml` file holds tasks that are performed regardless of distribution, and in our implementation this means it holds the largest number of tasks.

```yaml
---
# tasks/common.yml: installing works on both OSes
- name: Install baseline packages
  ansible.builtin.package:
    name: "{{ harden_packages }}"
    state: present
  tags: ["packages"]

- name: Deploy sysctl hardening file
  ansible.builtin.copy:
    dest: /etc/sysctl.d/99-hardening.conf
    mode: "0644"
    content: |
      # Managed by Ansible — kernel/host hardening
      {% for key, value in harden_sysctl.items() %}
      {{ key }} = {{ value }}
      {% endfor %}
    owner: root
    group: root
  notify: Apply sysctl hardening
  tags: ["sysctl"]

- name: Configure chrony
  ansible.builtin.copy:
    dest: /etc/chrony/chrony.conf
    mode: "0644"
    owner: root
    group: root
    content: |
      # Managed by Ansible
      {% for s in harden_chrony_servers %}
      pool {{ s }}
      {% endfor %}

      driftfile /var/lib/chrony/chrony.drift
      makestep 1.0 3
      rtcsync
      logdir /var/log/chrony
  notify: Restart chrony
  tags: ["chrony"]

- name: Enable and start chronyd
  ansible.builtin.service:
    name: "{{ harden_chrony_service }}"
    state: started
    enabled: true
  tags: ["chrony"]
- name: Set zsh as default shell for managed users
  ansible.builtin.user:
    name: "{{ item }}"
    shell: "{{ harden_zsh_path }}"
  loop: "{{ harden_zsh_users }}"
  tags: ["zsh"]

- name: Deploy hardened .zshrc for existing users
  ansible.builtin.copy:
    dest: "{{ '/root' if item == 'root' else '/home/' + item }}/.zshrc"
    mode: "0600"
    owner: "{{ item }}"
    group: "{{ item }}"
    content: |
      # Managed by Ansible
      umask 077

      HISTFILE="$HOME/.zsh_history"
      HISTSIZE=50000
      SAVEHIST=50000
      setopt SHARE_HISTORY HIST_IGNORE_DUPS HIST_REDUCE_BLANKS
      setopt AUTO_CD INTERACTIVE_COMMENTS

      bindkey -e
      autoload -Uz compinit && compinit
      PS1='%n@%m:%~ %# '

      alias ls='ls --color=auto'
      alias ll='ls -lah'
      alias grep='grep --color=auto'
  loop: "{{ harden_zsh_users }}"
  tags: ["zsh"]

- name: Ensure /etc/skel exists
  ansible.builtin.file:
    path: /etc/skel
    state: directory
    owner: root
    group: root
    mode: "0755"
  tags: ["zsh"]

- name: Deploy .zshrc skeleton for future users
  ansible.builtin.copy:
    dest: /etc/skel/.zshrc
    mode: "0644"
    owner: root
    group: root
    content: |
      # Managed by Ansible
      umask 077
      HISTFILE="$HOME/.zsh_history"
      HISTSIZE=50000
      SAVEHIST=50000
      setopt SHARE_HISTORY HIST_IGNORE_DUPS HIST_REDUCE_BLANKS
      bindkey -e
      autoload -Uz compinit && compinit
      PS1='%n@%m:%~ %# '
      alias ls='ls --color=auto'
      alias ll='ls -lah'
  tags: ["zsh"]

- name: Enable and start sshd
  ansible.builtin.service:
    name: "{{ harden_ssh_service }}"
    state: started
    enabled: true
  tags: ["ssh"]

# sshd_config uses "first match wins" semantics, so we PREPEND our block
# to guarantee it overrides any packaged defaults. The block is validated
# with `sshd -t` before it is ever written to disk.
- name: Apply SSH daemon hardening
  ansible.builtin.blockinfile:
    path: /etc/ssh/sshd_config
    insertbefore: BOF
    marker: "# {mark} ANSIBLE MANAGED SSH HARDENING"
    validate: /usr/sbin/sshd -t -f %s
    backup: true
    block: |
      Port {{ harden_ssh_port }}
      PermitRootLogin {{ harden_ssh_permit_root_login }}
      PasswordAuthentication no
      KbdInteractiveAuthentication no
      PubkeyAuthentication yes
      PermitEmptyPasswords no
      X11Forwarding no
      AllowAgentForwarding no
      AllowTcpForwarding no
      PermitTunnel no
      GatewayPorts no
      MaxAuthTries 3
      LoginGraceTime 30
      ClientAliveInterval 300
      ClientAliveCountMax 2
      IgnoreRhosts yes
      HostbasedAuthentication no
      UseDNS no
      {% if harden_ssh_ciphers is defined %}
      Ciphers {{ harden_ssh_ciphers }}
      {% endif %}
      {% if harden_ssh_macs is defined %}
      MACs {{ harden_ssh_macs }}
      {% endif %}
      {% if harden_ssh_kex_algorithms is defined %}
      KexAlgorithms {{ harden_ssh_kex_algorithms }}
      {% endif %}
  notify: Restart sshd
  tags: ["ssh"]

- name: Allow local port forwarding for monitoring access
  ansible.builtin.blockinfile:
    path: /etc/ssh/sshd_config
    insertafter: EOF
    marker: "# {mark} ANSIBLE MANAGED SSH TUNNEL ACCESS"
    validate: /usr/sbin/sshd -t -f %s
    block: |
      Match User {{ harden_ssh_tunnel_users | join(',') }}
          AllowTcpForwarding local
          PermitOpen localhost:3000 localhost:9090 localhost:9093
  when: harden_ssh_tunnel_users | length > 0
  notify: Restart sshd
  tags: ["ssh"]

```

#### OS Specific and Firewall Tasks

Both `roles/harden/tasks/Alpine.yml` and `roles/harden/tasks/Debian.yml` contain tasks specific to the respective distribution. The Same is true for the respective firewall tasks `roles/harden/tasks/firewall-Alpine.yml` and `roles/harden/tasks/firewall-Debian.yml`. The primary difference in the two different firewall files is the technology used to implement the firewall. For Alpine, it's native Awall was chosen, and for Debian standard nftables was used.

Below is each distribution specific task file followed by it's respective firewall task file.

##### Alpine

```yaml
---
- name: Update apk cache and upgrade all packages
  community.general.apk:
    update_cache: true
    upgrade: true
  tags: ["packages"]

- name: Check whether running kernel's modules still exist
  ansible.builtin.stat:
    path: "/lib/modules/{{ ansible_kernel }}"
  register: harden_kernel_modules

- name: Reboot into the upgraded kernel
  ansible.builtin.reboot:
  when: not harden_kernel_modules.stat.exists

```
##### firewall-Alpine
```yaml
---

# Once activated, awall DROPs all inbound traffic on the WAN zone except
# what is explicitly accepted here (loopback and established/related
# connections are handled automatically by awall). Outbound traffic
# remains allowed.
- name: Create awall base policy
  ansible.builtin.copy:
    dest: /etc/awall/optional/00-ansible-base.json
    mode: "0644"
    owner: root
    group: root
    content: |
      {
        "description": "Ansible-managed base host firewall",
        "zone": {
          "wan": { "iface": "{{ harden_firewall_wan_iface }}" }
        },
        "service": {
          "harden-tcp": { "proto": "tcp", "port": [{{ ([harden_ssh_port] + harden_firewall_allowed_tcp_ports) | join(', ') }}] }
        },
        "policy": [
          { "in": "_fw", "action": "accept" },
          { "in": "wan", "action": "drop" }
        ],
        "filter": [
          { "in": "wan", "out": "_fw", "service": "ping", "action": "accept" },
          { "in": "wan", "out": "_fw", "service": "harden-tcp", "action": "accept" }
        ]
      }
  register: harden_awall_policy_file
  tags: ["firewall"]

- name: Enable the awall base policy
  ansible.builtin.command: awall enable 00-ansible-base
  register: harden_awall_enable
  changed_when: harden_awall_enable.stdout | default('') | length > 0
  tags: ["firewall"]

- name: Activate the firewall
  ansible.builtin.command: awall activate --force
  when: harden_awall_policy_file is changed or harden_awall_enable is changed
  changed_when: true
  tags: ["firewall"]

- name: Load firewall rules at boot
  ansible.builtin.service:
    name: "{{ item }}"
    enabled: true
    state: started
    runlevel: default
  loop: "{{ harden_firewall_services }}"
  tags: ["firewall"]

```
##### Debian
```yaml
---
- name: Update apt cache and upgrade all packages
  ansible.builtin.apt:
    update_cache: true
    upgrade: dist
    cache_valid_time: 3600
  tags: ["packages"]

- name: Install unattended-upgrades
  ansible.builtin.apt:
    name: unattended-upgrades
    state: present
  tags: ["packages"]

- name: Enable automatic security updates
  ansible.builtin.copy:
    dest: /etc/apt/apt.conf.d/20auto-upgrades
    mode: "0644"
    owner: root
    group: root
    content: |
      APT::Periodic::Update-Package-Lists "1";
      APT::Periodic::Unattended-Upgrade "1";
  tags: ["packages"]

```
##### Firewall Debian

```yaml
---
- name: Write nftables ruleset
  ansible.builtin.copy:
    dest: /etc/nftables.conf
    mode: "0644"
    owner: root
    group: root
    validate: nft -c -f %s
    content: |
      #!/usr/sbin/nft -f
      # Managed by Ansible
      flush ruleset

      table inet filter {
        chain input {
          type filter hook input priority 0; policy drop;
          ct state established,related accept
          ct state invalid drop
          iif "lo" accept
          meta l4proto { icmp, ipv6-icmp } accept
          tcp dport { {{ ([harden_ssh_port] + harden_firewall_allowed_tcp_ports) | join(', ') }} } accept
        }
        chain forward {
          type filter hook forward priority 0; policy drop;
        }
        chain output {
          type filter hook output priority 0; policy accept;
        }
      }
  notify: Reload nftables
  tags: ["firewall"]

- name: Enable and start nftables
  ansible.builtin.service:
    name: nftables
    state: started
    enabled: true
  tags: ["firewall"]

```