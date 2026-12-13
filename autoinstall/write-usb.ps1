<#
  Writes a Debian ISO to a USB stick the way Rufus "ISO mode" does:
  GPT + one FAT32 partition + the ISO's files copied on. UEFI-bootable, and editable
  from Windows (needed for prepare-usb.ps1). Must run as Administrator.

  .\write-usb.ps1 -DiskNumber 3 -Iso C:\Users\me\Downloads\debian-13.8.0-amd64-netinst.iso
#>
param(
    [Parameter(Mandatory)] [int] $DiskNumber,
    [Parameter(Mandatory)] [string] $Iso,
    [string] $Log = "$env:TEMP\write-usb.log"
)
$ErrorActionPreference = "Stop"
Start-Transcript -Path $Log -Force | Out-Null
try {
    $disk = Get-Disk -Number $DiskNumber
    if ($disk.BusType -ne 'USB' -or $disk.IsBoot -or $disk.IsSystem) {
        throw "Disk $DiskNumber ($($disk.FriendlyName), $($disk.BusType)) is not a removable USB data disk - refusing."
    }
    Write-Host "Erasing disk $DiskNumber : $($disk.FriendlyName) $([math]::Round($disk.Size/1GB,1)) GB"

    Clear-Disk -Number $DiskNumber -RemoveData -RemoveOEM -Confirm:$false
    $disk = Get-Disk -Number $DiskNumber
    if ($disk.PartitionStyle -eq 'RAW') { Initialize-Disk -Number $DiskNumber -PartitionStyle GPT }
    else { Set-Disk -Number $DiskNumber -PartitionStyle GPT }

    # Windows won't format FAT32 above 32 GB; 8 GB is plenty for a netinst image.
    $part = New-Partition -DiskNumber $DiskNumber -Size 8GB -AssignDriveLetter `
            -GptType '{ebd0a0a2-b9e5-4433-87c0-68b6b72699c7}'
    Format-Volume -Partition $part -FileSystem FAT32 -NewFileSystemLabel DEBIAN -Confirm:$false | Out-Null
    $dst = (Get-Partition -DiskNumber $DiskNumber -PartitionNumber $part.PartitionNumber).DriveLetter + ':'

    $img = Mount-DiskImage -ImagePath $Iso -PassThru
    try {
        $src = ($img | Get-Volume).DriveLetter + ':'
        Write-Host "Copying $src -> $dst"
        robocopy "$src\" "$dst\" /E /NFL /NDL /NJH /R:1 /W:1 | Out-Null
        if ($LASTEXITCODE -ge 8) { throw "robocopy failed ($LASTEXITCODE)" }
    } finally { Dismount-DiskImage -ImagePath $Iso | Out-Null }

    if (-not (Test-Path "$dst\EFI\boot\bootx64.efi")) { throw "EFI loader missing after copy." }
    Write-Host "SUCCESS: USB written as $dst"
} catch {
    Write-Host "FAILED: $_"
} finally { Stop-Transcript | Out-Null }
