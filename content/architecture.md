---
title: Home Lab Architecture
draft: false
tags:
  - networking
  - diagram
  - homelab
---
## Mermaid Diagram

### Home Lab Network Diagram

* Two web servers with redundancy and load balancing

```mermaid
---
title: Home Lab Network Layout
---
flowchart TD
	subgraph ISP_NET
		WAN0@{ shape: bolt, label: "WAN $EXT_IP" }
		LAN0.1@{ shape: bolt, label: "LAN $INT_IP" }
	end
	subgraph Jupiter Router
		WAN1@{ shape: bolt, label: "WAN $EXT_IP" }
		LAN0@{ shape: bolt, label: "LAN0 10.0.0.1" }
		LAN1@{ shape: bolt, label: "LAN1 10.0.2.1" }
		DynDNS@{ shape: proc, label: "Dynamic DNS" }
	end
	subgraph Neptune 10.0.2.2
		Caddy1@{ shape: proc, label: "Web Server" }
		SDA1@{ shape: datastore, label: "SDA" }
	end
	subgraph Saturn 10.0.2.3
		Caddy2@{ shape: proc, label: "Web Server" }
		SDA2@{ shape: datastore, label: "SDA" }
	end
	subgraph Tera 10.0.0.10
		Desktop-1@{ shape: circle, label: "Desktop" }
	end
	subgraph Luna 10.0.0.11
		Desktop-2@{ shape: circle, label: "Desktop" }
	end
	subgraph Europa 10.0.0.13
		Hostapd@{ shape: proc, label: "Wlan0 192.168.3.1" }
		VPN@{ shape: collate, label: "VLan 10.2.0.2" }
	end
	subgraph Venus 10.0.2.12
		NFS@{ shape: datastore, label: "NFS" }
	end
	WWAN@{ shape: tri, label: "Wide Area Network" }
	
	LAN1<-->Caddy1
	LAN1<-->Caddy2
	LAN1<-->VPN
	LAN1<-->NFS
	LAN0<-->Desktop-1
	LAN0<-->Desktop-2
	DynDNS-->WAN1
	LAN0<-->WAN1
	LAN1<-->WAN1
	WAN1<-->LAN0.1
	WWAN<-->WAN0
```

### Example Architecture of Home Lab in Mermaid

Currently, mermaid's architecture layout is still in _beta_ development, and therefore consequentially only offers a mere handful of icons for distinguishing features. There are currently:

* Disk
* Database
* apache
* Cloud
* Internet
Adding a custom icon pack to this lineup is an available option, but the investment to achieve uniform operational consistency across the several platforms used during the creation of this documentation far exceeds it's utility.

```mermaid
architecture-beta
    group homelab(home)[Home Lab]
    
    group pundit(database)[Pundit] in homelab
	    service pgsql(database)[Postgres] in pundit
	    service mysql(database)[MySQL] in pundit
    
    group titan(server)[Titan] in homelab
	    service apache(server)[Apache] in titan
	
	group orion(server)[Orion] in homelab
	    service nginx(server)[Nginx] in orion
	
	service router(internet)[Router] in homelab
	
	apache{group}:B --> T:router 
	nginx{group}:B --> T:router
	
	pgsql{group}:B -- T:apache{group}
	mysql{group}:B -- T:nginx{group}

```

---

### Previous Network Diagram

Creating network diagrams using the _Dia_ diagram editor is a far easier approach.


![Network](Network.svg)
