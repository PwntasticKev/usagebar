import Foundation

/// The read-only PowerShell loop that runs on the second computer while UsageBar is connected.
///
/// The hypervisor counter includes work inside WSL and other virtual machines, which the normal
/// one can miss. Windows doesn't stop a command when its SSH connection drops, so the loop watches the
/// SSH session process (its grandparent) and quits with it. The time limit is a backstop.
///
/// Busy apps and GitHub Actions jobs are read inside WSL, only when WSL is already running,
/// and with a time limit so a stuck WSL can't stop the readings.
enum RemoteScript {
    /// Windows' default SSH shell cuts commands off at 8,191 characters. Plain base64 text stays well
    /// under that; PowerShell's own -EncodedCommand doubles the size.
    static var command: String {
        let encoded = Data(text.utf8).base64EncodedString()
        return "powershell -NoProfile -NonInteractive -Command "
            + "\"iex([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('\(encoded)')))\""
    }

    private static let text = #"""
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'
    function Counter($category, $name, $instance) {
      try {
        $c = New-Object Diagnostics.PerformanceCounter($category, $name, $instance, $true)
        [void]$c.NextValue()
        $c
      } catch { $null }
    }
    function Read-Value($c) { try { [double]$c.NextValue() } catch { $null } }
    function Text($v) {
      if ($null -eq $v) { '-' } else { $v.ToString('0.0', [Globalization.CultureInfo]::InvariantCulture) }
    }
    function Parent-Id($id) { (Get-CimInstance Win32_Process -Filter "ProcessId=$id").ParentProcessId }
    function Send($line) { [Console]::Out.WriteLine($line); [Console]::Out.Flush() }
    function Read-Wsl {
      if (-not (Get-Process vmmemWSL, vmmem -ErrorAction SilentlyContinue)) { return '' }
      $i = New-Object Diagnostics.ProcessStartInfo 'wsl.exe', '-e sh -c "ps -eo etimes=,args=; echo =====; top -b -n2 -d1 -w160"'
      $i.UseShellExecute = $false
      $i.RedirectStandardOutput = $true
      $p = [Diagnostics.Process]::Start($i)
      $out = $p.StandardOutput.ReadToEndAsync()
      if (-not $p.WaitForExit(6000)) { $p.Kill(); return '' }
      $out.Result
    }
    function Send-Activity {
      $jobs = @(); $apps = @(); $runners = 0
      $list, $top = (Read-Wsl) -split '=====\r?\n', 2
      foreach ($l in ($list -split '\n')) {
        if ($l -match '^\s*(\d+)\s+\S*/([^/\s]+)/bin[^/\s]*/Runner\.(Worker|Listener)\s') {
          if ($Matches[3] -eq 'Listener') { $runners++ } else { $jobs += @{ name = $Matches[2]; seconds = [int]$Matches[1] } }
        }
      }
      if ($top) {
        $rows = ($top -split 'PID USER')[-1] -split '\n' | Select-Object -Skip 1 | ForEach-Object {
          $f = $_.Trim() -split '\s+'
          if ($f.Count -ge 12 -and $f[11] -ne 'top') { [pscustomobject]@{ n = $f[11]; c = [double]$f[8] } }
        }
        $apps = @($rows | Group-Object n | ForEach-Object {
          @{ name = $_.Name; percent = [Math]::Round(($_.Group | Measure-Object c -Sum).Sum / [Environment]::ProcessorCount, 1) }
        } | Where-Object { $_.percent -ge \#(Config.activityMinPercent) } | Sort-Object { -$_.percent } | Select-Object -First \#(Config.activityAppCount))
      }
      $disk = $null
      try {
        $d = New-Object IO.DriveInfo $env:SystemDrive
        $disk = @{ freeBytes = $d.AvailableFreeSpace; totalBytes = $d.TotalSize }
      } catch { }
      Send ('\#(RemoteMessage.activityPrefix) ' + (@{ runners = $runners; jobs = @($jobs); apps = @($apps); disk = $disk } | ConvertTo-Json -Compress -Depth 4))
    }
    $session = Get-Process -Id (Parent-Id (Parent-Id $PID))
    $cpu = Counter 'Hyper-V Hypervisor Logical Processor' '% Total Run Time' '_Total'
    if (-not $cpu) { $cpu = Counter 'Processor' '% Processor Time' '_Total' }
    $free = Counter 'Memory' 'Available Bytes' ''
    $total = [double](Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory
    $zones = @()
    try {
      $names = (New-Object Diagnostics.PerformanceCounterCategory('Thermal Zone Information')).GetInstanceNames()
      $zones = @($names | ForEach-Object { Counter 'Thermal Zone Information' 'High Precision Temperature' $_ })
    } catch { }
    $end = (Get-Date).AddMinutes(\#(Config.remoteSessionMinutes))
    $n = 0
    Start-Sleep -Milliseconds 500
    while (-not $session.HasExited -and (Get-Date) -lt $end) {
      $c = Read-Value $cpu
      if ($null -ne $c) { $c = [Math]::Min(100, [Math]::Max(0, $c)) }
      $f = Read-Value $free
      $m = if ($null -ne $f) { (1 - $f / $total) * 100 } else { $null }
      $k = ($zones | ForEach-Object { Read-Value $_ } | Measure-Object -Maximum).Maximum
      $t = if ($k) { $k / 10 - 273.15 } else { $null }
      Send "\#(RemoteLine.prefix) $(Text $c) $(Text $m) $(Text $t)"
      if ($n++ % \#(Config.remoteActivityEvery) -eq 0) { try { Send-Activity } catch { } }
      Start-Sleep -Seconds \#(Config.remoteSampleSeconds)
    }
    """#
}
