# Automation: fastest way through the lab

The scripts below do most of the configuration for you. They were written but **not tested on real machines**, so read the output, fix what breaks, and note the fixes in `NOTES.md`.

## Linux server (`linux-server/scripts/`)

1. Install Ubuntu Server 24.04 (hostname `srv-linux01`, OpenSSH server) and set the static IP (`configs/netplan.yaml`).
2. From the host copy your SSH key: `ssh-copy-id <user>@10.10.10.20` (Windows: see the doc section 2).
3. Copy the scripts to the server and run:

```bash
scp linux-server/scripts/*.sh <user>@10.10.10.20:~
ssh <user>@10.10.10.20
chmod +x setup-linux-server.sh verify-linux-server.sh
sudo ADMIN_USER=<user> ./setup-linux-server.sh
sudo ./verify-linux-server.sh
```

The setup script refuses to run if no SSH key is installed, so it cannot lock you out.

## Windows Server (`windows-server/scripts/`)

1. Install Windows Server 2022, run Windows Update, then switch the adapter to Host-only.
2. Copy the whole `scripts` folder to the server (VirtualBox shared clipboard or shared folder).
3. In PowerShell as administrator:

```powershell
Set-ExecutionPolicy -Scope Process Bypass
cd C:\path\to\scripts
.\Setup-DC-Stage1.ps1      # run twice if prompted (rename, then promotion); the server restarts
# log in as LAB\Administrator
.\Setup-DC-Stage2.ps1
.\Verify-LabDC.ps1
```

Stage 2 asks for passwords (user accounts, admin account) interactively, nothing is stored in files.

## What the scripts do not cover

- Installing the operating systems and VirtualBox networking.
- Joining the Windows 11 client to the domain (`Add-Computer`, see the doc section 10).
- Screenshots, README text and your own notes: those have to be yours.
