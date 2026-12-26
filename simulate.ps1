$ErrorActionPreference = 'Stop'
$bin = 'C:\Xilinx\Vivado\2018.2\bin'
Set-Location $PSScriptRoot
New-Item -ItemType Directory -Force build | Out-Null
Push-Location build
try {
    $rtl = (Get-ChildItem ../DigitalLogicAnalyzer.srcs/sources_1/new/*.v).FullName
    & "$bin\xvlog.bat" @rtl ../analyzer_tb.v
    if ($LASTEXITCODE) { throw 'Compile failed' }
    & "$bin\xelab.bat" analyzer_tb -s analyzer_sim
    if ($LASTEXITCODE) { throw 'Elaboration failed' }
    & "$bin\xsim.bat" analyzer_sim -runall -log test.log
    if ($LASTEXITCODE -or !(Select-String 'PASS analyzer' test.log)) {throw 'Test failed'}
} finally { Pop-Location }
