$ErrorActionPreference = 'Stop'
$root = Join-Path $PSScriptRoot '..'
$setupPath = Join-Path (Join-Path $root 'src') 'Setup-Android.ps1'
$labPath = Join-Path (Join-Path $root 'src') 'Lab.ps1'
$setup = [IO.File]::ReadAllText($setupPath)
$lab = [IO.File]::ReadAllText($labPath)

$tokens = $null
$errors = $null
[void][System.Management.Automation.Language.Parser]::ParseFile($setupPath, [ref]$tokens, [ref]$errors)
if ($errors -and $errors.Count -gt 0) {
    throw "Android automatic setup contains a PowerShell syntax error: $($errors[0].Message)"
}
foreach ($required in @(
    '[switch]$BothProfiles',
    '[switch]$ConsentConfirmed',
    'WEmulDroid_API_35',
    'WEmulDroid_Play_API_35',
    'system-images;android-35;google_apis;x86_64',
    'system-images;android-35;google_apis_playstore;x86_64',
    '& $sdkManager "--sdk_root=$SdkRoot" --licenses',
    '@imagePackages',
    'Enable-WEmulDroidPhysicalKeyboard'
)) {
    if (-not $setup.Contains($required)) {
        throw "Automatic setup missing requirement: $required"
    }
}
foreach ($required in @(
    '$form.Add_Shown({',
    'setupAllPrompt',
    "'-BothProfiles'",
    'Start-Process -FilePath',
    "'keyboard-android'",
    "'keyboardHideConfirm'",
    '$script:CenterTimerTicks % 4'
)) {
    if (-not $lab.Contains($required)) {
        throw "First-run/keyboard/centering workflow missing: $required"
    }
}
if ($lab -notmatch '(?s)\$btnPcKeyboard\.Add_Click\(\{(?<body>.*?)\n\}\)') {
    throw 'The PC keyboard action was not found.'
}
if ($matches['body'].Contains("-Action 'keyboard-pc'")) {
    throw 'REGRESSION: PC keyboard primary button hides the Android keyboard and blocks sign-in.'
}
if ($setup.Contains('-wipe-data')) {
    throw 'Automatic setup must never wipe existing Android user data.'
}
Write-Host 'PASS: consented dual-profile Google Play provisioning, safe PC keyboard, and repeated window centering.'


# Load only selector functions, so the setup never starts and no fixture executable runs.
$setupAst = [System.Management.Automation.Language.Parser]::ParseFile($setupPath, [ref]$tokens, [ref]$errors)
foreach ($name in @('Read-WEmulDroidJavaMajor', 'Find-JavaHome')) {
    $definition = $setupAst.Find({ param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
    }, $true)
    if (-not $definition) { throw "Required selector function missing: $name" }
    . ([scriptblock]::Create($definition.Extent.Text))
}
$tempRoot = Join-Path ([IO.Path]::GetTempPath()) ('wemuldroid-java-test-' + [guid]::NewGuid().ToString('N'))
$oldJavaHome = $env:JAVA_HOME
$oldProgramFiles = $env:ProgramFiles
try {
    $env:ProgramFiles = Join-Path $tempRoot 'Program Files'
    $legacy = Join-Path $tempRoot 'old-java'
    $valid = Join-Path $env:ProgramFiles 'Eclipse Adoptium\jdk17'
    foreach ($candidateHome in @($legacy, $valid)) {
        New-Item -ItemType Directory -Path (Join-Path $candidateHome 'bin') -Force | Out-Null
        New-Item -ItemType File -Path (Join-Path $candidateHome 'bin\java.exe') | Out-Null
    }
    Set-Content -LiteralPath (Join-Path $legacy 'release') -Value 'JAVA_VERSION="1.8.0_402"'
    Set-Content -LiteralPath (Join-Path $valid 'release') -Value 'JAVA_VERSION="17.0.17+2"'
    $env:JAVA_HOME = $legacy
    if ((Read-WEmulDroidJavaMajor $legacy) -ne 8) { throw 'Java 8 fixture parsed incorrectly' }
    if ((Find-JavaHome) -ne $valid) { throw 'Java 8 JAVA_HOME hid an installed Java 17' }
    Set-Content -LiteralPath (Join-Path $legacy 'release') -Value 'JAVA_VERSION="21-ea"'
    if ((Find-JavaHome) -ne $legacy) { throw 'A compatible JAVA_HOME should retain priority' }
    Set-Content -LiteralPath (Join-Path $legacy 'release') -Value 'JAVA_VERSION="unknown"'
    if ((Find-JavaHome) -ne $valid) { throw 'Malformed metadata hid an installed Java 17' }
} finally {
    $env:JAVA_HOME = $oldJavaHome
    $env:ProgramFiles = $oldProgramFiles
    Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host 'PASS: unsupported and malformed Java homes never hide Java 17+.'
