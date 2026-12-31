#requires -Version 7.4
[CmdletBinding()]
param(
    [string]$Application,
    [string]$UserData,
    [string]$VivaldiPath,
    [string]$Profile = 'Default'
)
& "$PSScriptRoot\install.ps1" @PSBoundParameters -Uninstall
