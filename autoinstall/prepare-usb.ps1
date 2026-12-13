<#
.SYNOPSIS
  Turns a Debian 13 netinst USB stick (written with Rufus in ISO mode) into a
  hands-off installer for the entrance kiosk.

.EXAMPLE
  .\prepare-usb.ps1 -Drive E: -Url "http://192.168.1.20:8000/tv"
#>
param(
    [Parameter(Mandatory)] [string] $Drive,          # USB stick drive letter, e.g. E:
    [Parameter(Mandatory)] [string] $Url,            # page the TV shows
    [string] $AdminUser = "kioskadmin",   # "admin" is reserved by Debian 13
    [string] $Hostname  = "entrance-kiosk",
    [string[]] $KeyFile = @("$env:USERPROFILE\.ssh\id_ed25519.pub", "$env:USERPROFILE\.ssh\id_claude_kiosk.pub")   # SSH public keys; those that exist are added
)
$ErrorActionPreference = "Stop"
$here  = Split-Path -Parent $MyInvocation.MyCommand.Path
$Drive = $Drive.TrimEnd('\')
$grub  = "$Drive\boot\grub\grub.cfg"

function Write-Lf([string]$Path, [string]$Text) {
    # Linux tools need LF line endings and no BOM.
    [IO.File]::WriteAllText($Path, ($Text -replace "`r`n", "`n"), (New-Object Text.UTF8Encoding $false))
}

# --- sanity checks -----------------------------------------------------------
if ($Url -match '[<>]' -or $Url -notmatch '^https?://') {
    throw "-Url must be the real address, e.g. http://192.168.1.20:8000/tv (got '$Url')."
}
if (-not (Test-Path $grub) -or -not (Test-Path "$Drive\install.amd\vmlinuz")) {
    throw "$Drive doesn't look like a Debian netinst stick. Write the ISO with Rufus in *ISO mode* (GPT, FAT32) first."
}
$openssl = @("$env:ProgramFiles\Git\usr\bin\openssl.exe", (Get-Command openssl -ErrorAction SilentlyContinue).Source) |
           Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
if (-not $openssl) { throw "openssl not found (it comes with Git for Windows)." }

# --- admin password -> SHA-512 crypt hash (plain password never touches the stick)
$sec  = Read-Host "Password for '$AdminUser' on the Chromebox" -AsSecureString
$sec2 = Read-Host "Repeat password" -AsSecureString
$p1 = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec))
$p2 = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec2))
if ($p1 -ne $p2 -or $p1.Length -lt 8) { throw "Passwords don't match or are shorter than 8 characters." }
$hash = ($p1 | & $openssl passwd -6 -stdin).Trim()
$p1 = $p2 = $null

# --- preseed + kiosk files -----------------------------------------------------
$preseed = (Get-Content "$here\preseed.cfg" -Raw) `
    -replace '__HOSTNAME__', $Hostname `
    -replace '__ADMIN_USER__', $AdminUser `
    -replace '__ADMIN_HASH__', $hash.Replace('$', '$$')   # '$' is special in -replace
Write-Lf "$Drive\preseed.cfg" $preseed

New-Item -ItemType Directory -Force "$Drive\kiosk" | Out-Null
Write-Lf "$Drive\kiosk\setup-kiosk.sh" (Get-Content "$here\..\setup-kiosk.sh" -Raw)
Write-Lf "$Drive\kiosk\url" "$Url`n"
# Runs setup-kiosk.sh on the first real boot (the installer only copies files).
Write-Lf "$Drive\kiosk\kiosk-firstboot.service" (Get-Content "$here\kiosk-firstboot.service" -Raw)
$keys = @($KeyFile | Where-Object { Test-Path $_ })
if ($keys) {
    Write-Lf "$Drive\kiosk\authorized_keys" ((($keys | ForEach-Object { (Get-Content $_ -Raw).Trim() }) -join "`n") + "`n")
    Write-Host "SSH keys added: $($keys -join ', ') (password SSH logins will be disabled)"
} else {
    Remove-Item "$Drive\kiosk\authorized_keys" -ErrorAction SilentlyContinue
    Write-Host "No SSH key found - password SSH logins will stay on."
}

# --- boot menu: auto-install entry first, 5 s timeout --------------------------
if (-not (Test-Path "$grub.orig")) { Copy-Item $grub "$grub.orig" }
# Files copied from an ISO keep the read-only flag.
Get-ChildItem $grub, "$grub.orig" | ForEach-Object { $_.IsReadOnly = $false }
$orig  = Get-Content "$grub.orig"
$entry = @"
set default=0
set timeout=5
menuentry 'AUTO-INSTALL entrance kiosk (ERASES internal disk)' {
    linux  /install.amd/vmlinuz auto=true priority=critical preseed/file=/cdrom/preseed.cfg locale=en_NZ.UTF-8 keymap=us hostname=$Hostname domain= modprobe.blacklist=iwlwifi netcfg/link_wait_timeout=20 --- quiet
    initrd /install.amd/initrd.gz
}
"@
$out = New-Object Collections.Generic.List[string]
$inserted = $false
foreach ($line in $orig) {
    if ($line -match '^\s*set\s+(timeout|default)=') { continue }
    if (-not $inserted -and $line -match '^\s*menuentry\b') { $out.Add($entry); $inserted = $true }
    $out.Add($line)
}
if (-not $inserted) { throw "Couldn't find a menuentry in grub.cfg - stick not modified boot-wise." }
Write-Lf $grub ($out -join "`n")

Write-Host ""
Write-Host "USB ready. Plug it + Ethernet into the Chromebox and power on."
Write-Host "It installs (~15-30 min) and POWERS OFF. Remove the stick and power on: the first boot"
Write-Host "runs the kiosk setup (~5-10 min, progress on screen), then reboots into the kiosk."
Write-Host "Then:  ssh $AdminUser@$Hostname.local"
