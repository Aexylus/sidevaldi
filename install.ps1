#requires -Version 7.4
using namespace System.Text.Json.Nodes
[CmdletBinding()]
param(
    [string]$Application,
    [string]$UserData,
    [string]$VivaldiPath,
    [ValidateNotNullOrEmpty()]
    [string]$Profile = 'Default',
    [switch]$Uninstall
)
$ErrorActionPreference = 'Stop'

function Find-VivaldiApplication([string]$Location) {
    if ([string]::IsNullOrWhiteSpace($Location)) { return }
    $path = [Environment]::ExpandEnvironmentVariables($Location.Trim().Trim('"'))
    if ([IO.Path]::GetFileName($path) -eq 'vivaldi.exe') {
        $path = Split-Path -Path $path -Parent
        if (!$path) { $path = '.' }
    }
    foreach ($candidate in @($path, "$path\Application")) {
        if (Test-Path -LiteralPath "$candidate\vivaldi.exe" -PathType Leaf -ErrorAction SilentlyContinue) {
            return (Get-Item -LiteralPath $candidate).FullName.TrimEnd('\')
        }
    }
}

function Get-VivaldiLocations {
    foreach ($hive in 'HKCU:', 'HKLM:') {
        foreach ($software in "$hive\Software", "$hive\Software\WOW6432Node") {
            $windows = "$software\Microsoft\Windows\CurrentVersion"
            Get-ItemProperty "$windows\Uninstall\*" -ErrorAction SilentlyContinue |
                Where-Object { $_.DisplayName -like 'Vivaldi*' } |
                ForEach-Object { $_.InstallLocation }
            $key = Get-Item -LiteralPath "$windows\App Paths\vivaldi.exe" -ErrorAction SilentlyContinue
            if ($key) { $key.GetValue('') }
        }
    }
    foreach ($base in $env:LOCALAPPDATA, $env:ProgramFiles, ${env:ProgramFiles(x86)}) {
        if ($base) { "$base\Vivaldi\Application" }
    }
    Get-Command vivaldi, vivaldi.exe -CommandType Application -All -ErrorAction SilentlyContinue |
        ForEach-Object { $_.Source }
}

if ($VivaldiPath -and $Application) { throw 'Specify either -VivaldiPath or -Application.' }
if ($VivaldiPath -or $Application) {
    $location = $VivaldiPath ? $VivaldiPath : $Application
    $Application = Find-VivaldiApplication $location
    if (!$Application) { throw "Cannot find vivaldi.exe at '$location'. Check -VivaldiPath or -Application." }
} else {
    $installs = @(Get-VivaldiLocations | ForEach-Object { Find-VivaldiApplication $_ } | Sort-Object -Unique)
    if ($installs.Count -ne 1) {
        $message = if (!$installs.Count) { 'No Vivaldi installation found.' } else {
            "Multiple Vivaldi installations found:`n  " + ($installs -join "`n  ")
        }
        throw "$message`nSpecify -VivaldiPath (root, Application or vivaldi.exe) or -Application, and -UserData for a custom data directory."
    }
    $Application = $installs[0]
}
if (!$UserData) {
    $root = Split-Path -Path $Application -Parent
    $UserData = "$env:LOCALAPPDATA\Vivaldi\User Data"
    if ((Test-Path -LiteralPath "$root\User Data" -PathType Container) -or
        (Test-Path -LiteralPath "$Application\stp.viv") -or (Test-Path -LiteralPath "$root\stp.viv")) {
        $UserData = "$root\User Data"
    }
}
if ($Profile -in '.', '..' -or $Profile -match '[. ]$' -or $Profile.IndexOfAny([IO.Path]::GetInvalidFileNameChars()) -ge 0) {
    throw 'Pass a single profile folder name such as Default or "Profile 1" to -Profile.'
}
$UserData = (Resolve-Path -LiteralPath $UserData).Path
$version = (Get-Item -LiteralPath "$Application\vivaldi.exe").VersionInfo.ProductVersion
if ($version -notmatch '^\d+\.\d+\.\d+\.\d+$') { throw 'Unknown Vivaldi version.' }
$resources = "$Application\$version\resources\vivaldi"
$window = "$resources\window.html"
$prefPath = "$UserData\$Profile\Preferences"
$localPath = "$UserData\Local State"
$backup = "$UserData\Sidevaldi"
# Keep the original Default record compatible with earlier installs.
$statePath = if ($Profile -eq 'Default') { "$backup\state.json" } else { "$backup\state-$Profile.json" }
$js = 'sidevaldi-reverse-tabs.js'
$tag = '<!-- Sidevaldi -->' + '<script src="sidevaldi-reverse-tabs.js" defer></script>'
$flag = 'vivaldi-css-mods@1'

function Assert-VivaldiClosed {
    if (Get-Process -Name vivaldi -ErrorAction SilentlyContinue) {
        throw 'Exit Vivaldi completely before running this script. No browser process will be killed.'
    }
}

function Read-Document([string]$Path) {
    return ,([JsonNode]::Parse([IO.File]::ReadAllText($Path)))
}

function Write-Atomic([string]$Path, [string]$Content) {
    Assert-VivaldiClosed
    $temp = "$Path.$([guid]::NewGuid()).tmp"
    try {
        [IO.File]::WriteAllText($temp, $Content)
        [IO.File]::Move($temp, $Path, $true)
    } finally {
        if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) }
    }
}

function Get-Section([JsonObject]$Root, [string]$Key) {
    if (!$Root.ContainsKey($Key)) { $Root[$Key] = [JsonObject]::new() }
    if ($Root[$Key] -isnot [JsonObject]) { throw "Invalid section $Key" }
    return ,$Root[$Key]
}

Assert-VivaldiClosed
$otherState = Get-ChildItem -LiteralPath $backup -File -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -match '^state(-.+)?\.json$' -and $_.FullName -ne $statePath } |
    Select-Object -First 1
if ($Uninstall -and !(Test-Path -LiteralPath $statePath)) {
    Write-Output 'Sidevaldi is not installed for this profile.'
    return
}
if (!(Test-Path -LiteralPath $prefPath -PathType Leaf)) {
    throw "No Preferences file at '$prefPath'. Check -UserData and -Profile or open the profile once in Vivaldi."
}
$prefs = Read-Document $prefPath
$local = Read-Document $localPath
$newSections = [JsonArray]::new()
function Get-TrackedSection([JsonObject]$Parent, [string]$Path) {
    $key = $Path.Split('.')[-1]
    if (!$Parent.ContainsKey($key)) { $newSections.Insert(0, [JsonValue]::Create($Path)) }
    return ,(Get-Section $Parent $key)
}
$vivaldi = Get-TrackedSection $prefs 'vivaldi'
$browser = Get-TrackedSection $local 'browser'
$themes = Get-TrackedSection $vivaldi 'vivaldi.themes'
$theme = Read-Document "$PSScriptRoot\theme\sidevaldi-theme.json"
$themeId = $theme['id'].ToString()
$flagsKey = 'enabled_labs_experiments'
if (!$browser.ContainsKey($flagsKey)) {
    $newSections.Insert(0, [JsonValue]::Create("browser.$flagsKey"))
    $browser[$flagsKey] = [JsonArray]::new()
}
$flags = $browser[$flagsKey]
if (!$themes.ContainsKey('user')) {
    $newSections.Insert(0, [JsonValue]::Create('vivaldi.themes.user'))
    $themes['user'] = [JsonArray]::new()
}
$userThemes = $themes['user']
if ($flags -isnot [JsonArray] -or $userThemes -isnot [JsonArray]) { throw 'Unexpected list format.' }
$existing = -1
for ($i = 0; $i -lt $userThemes.Count; $i++) {
    if ([string]$userThemes[$i]['id'] -eq $themeId) { $existing = $i }
}

if (Test-Path -LiteralPath $statePath) {
    $state = Read-Document $statePath
} else {
    $state = [JsonNode]::Parse('{"original":{},"applied":{},"flags":[],"versions":[]}')
    $state['created'] = $newSections
    $state['addedTheme'] = [JsonValue]::Create(($existing -lt 0))
    if ($otherState) {
        # All profiles in this User Data directory share Local State.
        $shared = Read-Document $otherState.FullName
        $state['flags'] = $shared['flags'].DeepClone()
        foreach ($section in $shared['created']) {
            if ([string]$section -match '^browser(\.|$)') { $newSections.Add($section.DeepClone()) }
        }
    } else {
        foreach ($entry in $flags) {
            if ([string]$entry -match '^vivaldi-css-mods(@.*)?$') { $state['flags'].Add($entry.DeepClone()) }
        }
    }
}

# Record only affected leaf values. Do not replay an old profile on uninstall.
function Set-Preference([string]$Path, $Value) {
    $parts = $Path.Split('.')
    $parent = $vivaldi
    $prefix = 'vivaldi'
    foreach ($key in $parts[0..($parts.Length - 2)]) {
        $prefix += ".$key"
        if ($Uninstall -and !$parent.ContainsKey($key)) { return }
        $parent = Get-TrackedSection $parent $prefix
    }
    $key = $parts[-1]
    if ($Uninstall) {
        if (![JsonNode]::DeepEquals($parent[$key], $state['applied'][$Path])) { return }
        if ($state['original'].ContainsKey($Path)) {
            $parent[$key] = $state['original'][$Path]?.DeepClone()
        } else {
            [void]$parent.Remove($key)
        }
    } else {
        if (!$state['applied'].ContainsKey($Path) -and $parent.ContainsKey($key)) {
            $state['original'][$Path] = $parent[$key]?.DeepClone()
        }
        $node = [JsonNode]::Parse((ConvertTo-Json -InputObject $Value -Compress))
        $parent[$key] = $node
        $state['applied'][$Path] = $node.DeepClone()
    }
}

if ($Uninstall) {
    foreach ($path in @($state['applied'].GetEnumerator() | ForEach-Object Key)) {
        Set-Preference $path
    }
    if ($existing -ge 0 -and $state['addedTheme'].ToString() -eq 'true') {
        $userThemes.RemoveAt($existing)
    }
} else {
    $html = [IO.File]::ReadAllText($window)
    if (!$html.Contains('</body>')) { throw 'Unsupported window.html layout.' }
    $source = [IO.File]::ReadAllText("$PSScriptRoot\js\$js")
    $css = (Get-Item -LiteralPath "$PSScriptRoot\css\sidevaldi.css").DirectoryName
    if ($existing -lt 0) { $userThemes.Add($theme) }
    Set-Preference 'themes.current' $themeId
    Set-Preference 'theme.schedule.enabled' 0
    Set-Preference 'appearance.css_ui_mods_directory' $css
    Set-Preference 'appearance.density' $false
    Set-Preference 'appearance.disable_title_bar' $true
    Set-Preference 'windows.use_native_decoration' $false
    Set-Preference 'status_bar.display' 2
    Set-Preference 'address_bar.position' 0
    Set-Preference 'address_bar.visible' $true
    Set-Preference 'tabs.visible' $true
    # Default to left and keep a user's right-hand layout on refresh.
    if ($vivaldi['tabs']?['bar']?['position']?.ToString() -ne '2') {
        Set-Preference 'tabs.bar.position' 1
    }
    Set-Preference 'tabs.bar.width' 224
    Set-Preference 'toolbars.navigation' @(
        'PanelToggle','FlexibleSpacer','Back','Forward','Reload','AddressField','NewTab',
        'FlexibleSpacer','Extensions','UpdateButton','AccountButton'
    )
    Set-Preference 'toolbars.tabbar_before' @()
    Set-Preference 'toolbars.tabbar_after' @('WorkspaceButton','TabButton','NewTab')
}

for ($i = $flags.Count - 1; $i -ge 0; $i--) {
    if ([string]$flags[$i] -match '^vivaldi-css-mods(@.*)?$') { $flags.RemoveAt($i) }
}
if ($Uninstall) {
    if ($otherState) {
        $flags.Add([JsonValue]::Create($flag))
        # The last profile to uninstall removes the shared window script.
        $shared = Read-Document $otherState.FullName
        foreach ($build in $state['versions']) {
            if ([string]$build -notin @($shared['versions'] | ForEach-Object { [string]$_ })) {
                $shared['versions'].Add($build.DeepClone())
            }
        }
        Write-Atomic $otherState.FullName ($shared.ToJsonString())
    } else {
        foreach ($entry in $state['flags']) { $flags.Add($entry.DeepClone()) }
    }
    # Children precede their parents. Keep any section with new user data.
    foreach ($section in $state['created']) {
        $keys = ([string]$section).Split('.')
        $parent = if ($keys[0] -eq 'browser') { ,$local } else { ,$prefs }
        for ($i = 0; $i -lt $keys.Length - 1 -and $null -ne $parent; $i++) {
            $parent = $parent[$keys[$i]]
        }
        if ($null -ne $parent -and $parent[$keys[-1]].Count -eq 0) {
            [void]$parent.Remove($keys[-1])
        }
    }
    foreach ($item in $state['versions']) {
        if ($otherState) { break }
        $build = [string]$item
        if ($build -notmatch '^\d+\.\d+\.\d+\.\d+$') { throw 'Invalid version in backup.' }
        $folder = "$Application\$build\resources\vivaldi"
        $file = "$folder\window.html"
        if (![IO.File]::Exists($file)) { continue }
        $html = [IO.File]::ReadAllText($file)
        if ($html.Contains($tag)) {
            Write-Atomic $file ($html.Replace($tag, ''))
            [IO.File]::Delete("$folder\$js")
        }
    }
} else {
    $flags.Add([JsonValue]::Create($flag))
    [void][IO.Directory]::CreateDirectory($backup)
    $original = "$backup\window-$version.html"
    if (![IO.File]::Exists($original)) {
        if ([IO.File]::Exists("$resources\$js") -and !$html.Contains($tag)) {
            throw "$resources\$js already exists without the Sidevaldi marker."
        }
        [IO.File]::Copy($window, $original)
    }
    if ($version -notin @($state['versions'] | ForEach-Object { [string]$_ })) {
        $state['versions'].Add([JsonValue]::Create($version))
    }
    Write-Atomic $statePath ($state.ToJsonString())
    Write-Atomic "$resources\$js" $source
    if (!$html.Contains($tag)) { Write-Atomic $window ($html.Replace('</body>', "$tag</body>")) }
}
Write-Atomic $localPath ($local.ToJsonString())
Write-Atomic $prefPath ($prefs.ToJsonString())
if ($Uninstall) {
    [IO.File]::Delete($statePath)
    Write-Output "Removed Sidevaldi. Original window backups remain in $backup."
} else {
    Write-Output "Installed Sidevaldi for Vivaldi $version, profile $Profile. Backups in $backup."
}
