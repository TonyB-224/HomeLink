# HomeLink

> One-click deployment for a complete self-hosted remote access environment.

HomeLink automates the setup of a secure home access server by configuring the underlying infrastructure needed for remote connectivity, application hosting, and game streaming. The goal is to remove the hours of manual setup normally required to get a new machine ready.

---

## What HomeLink Sets Up

After a fresh Windows installation, HomeLink automatically configures the host by:

- Installing WSL 2
- Installing Ubuntu
- Installing Docker Desktop
- Installing and configuring WireGuard VPN
- Installing Sunshine for remote game streaming
- Verifying installer integrity before execution
- Generating VPN client configuration
- Generating router port-forwarding instructions
- Starting required services
- Resuming setup automatically after reboot when necessary

The entire deployment is designed to require minimal user interaction.

---

## Current Features

### Automated Environment Provisioning

HomeLink prepares a Windows machine to act as a self-hosted remote access server with a single installer.

### Secure Remote Access

Creates a WireGuard-based VPN allowing secure access back to your home network from anywhere.

### Remote Game Streaming

Installs Sunshine, making the host immediately compatible with Moonlight clients after pairing.

### Docker Ready

Installs Docker Desktop so self-hosted applications can be deployed without additional configuration.

### WSL Integration

Automatically enables WSL 2 and provisions Ubuntu to support Linux-native tooling and containers.

### Integrity Verification

Installer packages are validated before installation to help ensure deployment integrity.

### Configuration Generation

Automatically creates:

- HomeLink Access.txt
- Router Setup.txt

These contain the information needed to connect clients and configure the router.

---

## Typical Use Cases

- Secure remote desktop access
- Self-hosted application management
- Remote development
- Accessing internal services over VPN
- Running Docker workloads remotely
- Moonlight/Sunshine game streaming
- Managing projects like Atlas from anywhere

---

## Planned Features

- Automatic DDNS configuration
- Remote health monitoring
- Web management dashboard
- Automated updates
- Multi-device provisioning
- Backup and restore
- Remote diagnostics
- Atlas integration for secure remote management

---

## Design Goals

- One-click deployment
- Minimal manual configuration
- Local-first architecture
- Secure remote access
- Self-hosted by default
- Repeatable setup
- Easy recovery after reinstall

---

## Requirements

- Windows 11
- Administrator privileges
- Internet connection during setup
- Router capable of UDP port forwarding
- Moonlight (optional for game streaming)

---

## Philosophy

HomeLink exists to eliminate repetitive infrastructure setup. Instead of manually installing WSL, Docker, WireGuard, Sunshine, generating VPN configs, and configuring everything individually, HomeLink turns that process into a single deployment that leaves the machine ready for secure remote access.
