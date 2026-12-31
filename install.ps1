#requires -Version 5.1
using namespace System.Runtime.Serialization.Json
using namespace System.Xml.Linq
[CmdletBinding()]
param(
    [string]$Application,
    [string]$UserData,
    [string]$VivaldiPath,
    [ValidateNotNullOrEmpty()]
    [string]$Profile = 'Default',
    [switch]$Uninstall,
    [switch]$ResetTheme
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Runtime.Serialization, System.Xml.Linq
$utf8 = [Text.UTF8Encoding]::new($false)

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
    $location = if ($VivaldiPath) { $VivaldiPath } else { $Application }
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

# The .NET JSON reader exposes a typed XML tree on both runtimes. This keeps
# case-sensitive keys, number text and array boundaries out of the PS pipeline.
function Read-JsonText([string]$Text) {
    $reader = [JsonReaderWriterFactory]::CreateJsonReader($utf8.GetBytes($Text), [Xml.XmlDictionaryReaderQuotas]::Max)
    try { return [XElement]::Load($reader, [LoadOptions]::PreserveWhitespace) }
    finally { $reader.Dispose() }
}

function Read-Document([string]$Path) {
    $root = Read-JsonText ([IO.File]::ReadAllText($Path))
    if ($root.Attribute('type').Value -ne 'object') { throw "Expected a JSON object in '$Path'." }
    return $root
}

function ConvertTo-JsonText([XElement]$Root) {
    $stream = [IO.MemoryStream]::new()
    $writer = [JsonReaderWriterFactory]::CreateJsonWriter($stream, $utf8, $false)
    $reader = $Root.CreateReader()
    try {
        $writer.WriteNode($reader, $false)
        $writer.Flush()
        return $utf8.GetString($stream.ToArray())
    } finally {
        $reader.Dispose()
        $writer.Dispose()
        $stream.Dispose()
    }
}

function New-JsonValue($Value, [string]$Name = 'item') {
    # Only encode our own scalar values and flat arrays here.
    $node = Read-JsonText (ConvertTo-Json -InputObject $Value -Depth 100 -Compress)
    $node.Name = $Name
    return $node
}

function Set-JsonMember([XElement]$Parent, [string]$Key, [XElement]$Node) {
    $copy = [XElement]::new($Node)
    $copy.Name = $Key
    $old = $Parent.Element($Key)
    if ($old) { $old.ReplaceWith($copy) } else { $Parent.Add($copy) }
}

function Write-Atomic([string]$Path, [string]$Content) {
    Assert-VivaldiClosed
    $temp = "$Path.$([guid]::NewGuid()).tmp"
    try {
        [IO.File]::WriteAllText($temp, $Content, $utf8)
        if ([IO.File]::Exists($Path)) {
            # PowerShell converts a plain $null string argument to an empty path.
            [IO.File]::Replace($temp, $Path, [NullString]::Value)
        } else {
            [IO.File]::Move($temp, $Path)
        }
    } finally {
        if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) }
    }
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
$newSections = Read-JsonText '[]'
$newSections.Name = 'created'
function Get-TrackedSection([XElement]$Parent, [string]$Path, [string]$Type = 'object') {
    $key = $Path.Split('.')[-1]
    $section = $Parent.Element($key)
    if (!$section) {
        $newSections.AddFirst((New-JsonValue $Path))
        $section = [XElement]::new([XName]::Get($key))
        $section.SetAttributeValue('type', $Type)
        $Parent.Add($section)
    }
    if ($section.Attribute('type').Value -ne $Type) { throw "Invalid section $Path" }
    return $section
}
$vivaldi = Get-TrackedSection $prefs 'vivaldi'
$browser = Get-TrackedSection $local 'browser'
$themes = Get-TrackedSection $vivaldi 'vivaldi.themes'
$theme = Read-Document "$PSScriptRoot\theme\sidevaldi-theme.json"
$theme.Name = 'item'
$themeId = $theme.Element('id').Value
if (!$themeId) { throw 'Missing Sidevaldi theme ID.' }
$flags = Get-TrackedSection $browser 'browser.enabled_labs_experiments' 'array'
$userThemes = Get-TrackedSection $themes 'vivaldi.themes.user' 'array'
$existing = $userThemes.Elements() | Where-Object { $_.Element('id').Value -eq $themeId } | Select-Object -Last 1
$cssFlags = @($flags.Elements() | Where-Object { $_.Value -match '^vivaldi-css-mods(@.*)?$' })

if (Test-Path -LiteralPath $statePath) {
    $state = Read-Document $statePath
} else {
    $state = Read-JsonText '{"original":{},"applied":{},"flags":[],"versions":[]}'
    $state.Add($newSections)
    $state.Add((New-JsonValue ($null -eq $existing) 'addedTheme'))
    if ($otherState) {
        # All profiles in this User Data directory share Local State.
        $shared = Read-Document $otherState.FullName
        Set-JsonMember $state 'flags' $shared.Element('flags')
        foreach ($section in $shared.Element('created').Elements()) {
            if ($section.Value -match '^browser(\.|$)') { $newSections.Add($section) }
        }
    } else {
        foreach ($entry in $cssFlags) { $state.Element('flags').Add($entry) }
    }
}
$applied = $state.Element('applied')
$originals = $state.Element('original')
$versions = $state.Element('versions')

# Record only affected leaf values. Do not replay an old profile on uninstall.
function Set-Preference([string]$Path, $Value) {
    $parts = $Path.Split('.')
    $parent = $vivaldi
    $prefix = 'vivaldi'
    foreach ($key in $parts[0..($parts.Length - 2)]) {
        $prefix += ".$key"
        if ($Uninstall -and !$parent.Element($key)) { return }
        $parent = Get-TrackedSection $parent $prefix
    }
    $key = $parts[-1]
    $current = $parent.Element($key)
    if ($Uninstall) {
        # State keys are dotted paths. Compare with the leaf name in Preferences.
        $expected = [XElement]::new($applied.Element($Path))
        $expected.Name = $key
        if (![XNode]::DeepEquals($current, $expected)) { return }
        if ($originals.Element($Path)) {
            Set-JsonMember $parent $key $originals.Element($Path)
        } else {
            $current.Remove()
        }
    } else {
        if (!$applied.Element($Path) -and $current) {
            Set-JsonMember $originals $Path $current
        }
        $node = New-JsonValue $Value
        Set-JsonMember $parent $key $node
        Set-JsonMember $applied $Path $node
    }
}

if ($Uninstall) {
    foreach ($entry in $applied.Elements()) { Set-Preference $entry.Name.LocalName }
    if ($existing -and $state.Element('addedTheme').Value -eq 'true') { $existing.Remove() }
} else {
    $html = [IO.File]::ReadAllText($window)
    if (!$html.Contains('</body>')) { throw 'Unsupported window.html layout.' }
    $source = [IO.File]::ReadAllText("$PSScriptRoot\js\$js")
    $css = (Get-Item -LiteralPath "$PSScriptRoot\css\sidevaldi.css").DirectoryName
    if (!$existing) {
        $userThemes.Add($theme)
    } elseif ($ResetTheme) {
        $existing.ReplaceWith($theme)
    } elseif ($existing.Element('colorAccentBg').Value -ceq '#667eaa' -and
              $existing.Element('colorBg').Value -ceq '#202124') {
        # Vivaldi also scales manual accents by the saturation limit.
        if ($existing.Element('accentSaturationLimit').Value -eq '0.75') {
            Set-JsonMember $existing 'accentSaturationLimit' $theme.Element('accentSaturationLimit')
        }
        foreach ($key in 'colorAccentBg', 'colorBg') {
            Set-JsonMember $existing $key $theme.Element($key)
        }
    }
    Set-Preference 'themes.current' $themeId
    Set-Preference 'theme.schedule.enabled' 0
    Set-Preference 'appearance.css_ui_mods_directory' $css
    Set-Preference 'appearance.density' $false
    Set-Preference 'appearance.disable_title_bar' $true
    Set-Preference 'windows.use_native_decoration' $false
    Set-Preference 'status_bar.display' 2
    Set-Preference 'address_bar.position' 0
    Set-Preference 'address_bar.visible' $true
    Set-Preference 'address_bar.show_full_url' $true
    Set-Preference 'address_bar.select_on_click' $true
    Set-Preference 'tabs.visible' $true
    # Vivaldi only marks discarded tabs in the UI when dimming is enabled.
    if (!$vivaldi.Element('tabs').Element('dim_hibernated')) {
        Set-Preference 'tabs.dim_hibernated' $true
    }
    # Default to left and keep a user's right-hand layout on refresh.
    $bar = $vivaldi.Element('tabs').Element('bar')
    if (!$bar -or $bar.Element('position').Value -ne '2') {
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

foreach ($entry in $cssFlags) { $entry.Remove() }
if (!$Uninstall -or $otherState) { $flags.Add((New-JsonValue $flag)) }
if ($Uninstall) {
    if ($otherState) {
        # The last profile to uninstall removes the shared window script.
        $shared = Read-Document $otherState.FullName
        $sharedVersions = $shared.Element('versions')
        foreach ($build in $versions.Elements()) {
            if ($build.Value -notin $sharedVersions.Elements().Value) { $sharedVersions.Add($build) }
        }
        Write-Atomic $otherState.FullName (ConvertTo-JsonText $shared)
    } else {
        foreach ($entry in $state.Element('flags').Elements()) { $flags.Add($entry) }
    }
    # Children precede their parents. Keep any section with new user data.
    foreach ($section in $state.Element('created').Elements()) {
        $keys = $section.Value.Split('.')
        $parent = if ($keys[0] -eq 'browser') { $local } else { $prefs }
        foreach ($key in $keys) {
            $parent = $parent.Element($key)
            if (!$parent) { break }
        }
        if ($parent -and !$parent.HasElements) { $parent.Remove() }
    }
    foreach ($item in $versions.Elements()) {
        if ($otherState) { break }
        $build = $item.Value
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
    [void][IO.Directory]::CreateDirectory($backup)
    $original = "$backup\window-$version.html"
    if (![IO.File]::Exists($original)) {
        if ([IO.File]::Exists("$resources\$js") -and !$html.Contains($tag)) {
            throw "$resources\$js already exists without the Sidevaldi marker."
        }
        [IO.File]::Copy($window, $original)
    }
    if ($version -notin $versions.Elements().Value) {
        $versions.Add((New-JsonValue $version))
    }
    Write-Atomic $statePath (ConvertTo-JsonText $state)
    Write-Atomic "$resources\$js" $source
    if (!$html.Contains($tag)) { Write-Atomic $window ($html.Replace('</body>', "$tag</body>")) }
}
Write-Atomic $localPath (ConvertTo-JsonText $local)
Write-Atomic $prefPath (ConvertTo-JsonText $prefs)
if ($Uninstall) {
    [IO.File]::Delete($statePath)
    Write-Output "Removed Sidevaldi. Original window backups remain in $backup."
} else {
    Write-Output "Installed Sidevaldi for Vivaldi $version, profile $Profile. Backups in $backup."
}
