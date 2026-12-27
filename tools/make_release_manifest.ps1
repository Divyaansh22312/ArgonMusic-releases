$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
$NodeScript = Join-Path $ScriptDir "make_release_manifest.js"
& node $NodeScript $args
