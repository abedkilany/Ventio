# Local Flutter Debug timeline capture; temporary tracing settings restored in finally.
# No tests, builds, app source changes, or uploads.
param([ValidateRange(5,30)][int]$Seconds = 15)
$ErrorActionPreference = 'Stop'
$raw = Read-Host 'Paste the local Dart VM Service URL from flutter run (not the DevTools URL)'
$uri = $null
if (-not [Uri]::TryCreate($raw.Trim(), [UriKind]::Absolute, [ref]$uri) -or
    -not $uri.IsLoopback -or $uri.Scheme -notin @('http','https','ws','wss') -or
    $uri.UserInfo -or $uri.Query -or $uri.Fragment) {
    throw 'A direct loopback VM Service URL is required.'
}
$builder = New-Object System.UriBuilder($uri)
if ($uri.Scheme -eq 'http') { $builder.Scheme = 'ws' }
if ($uri.Scheme -eq 'https') { $builder.Scheme = 'wss' }
$builder.Port = $uri.Port
if (-not $builder.Path.EndsWith('/ws')) {
    $builder.Path = $builder.Path.TrimEnd('/') + '/ws'
}
$socket = New-Object System.Net.WebSockets.ClientWebSocket
$script:requestId = 0
function Invoke-VMRpc([string]$Method, [hashtable]$Parameters = @{}) {
    $script:requestId++
    $id = $script:requestId
    $json = @{jsonrpc='2.0';id=$id;method=$Method;params=$Parameters} | ConvertTo-Json -Compress -Depth 6
    $bytes = [Text.Encoding]::UTF8.GetBytes($json)
    $cts = New-Object System.Threading.CancellationTokenSource
    $cts.CancelAfter(45000)
    try {
        $socket.SendAsync([ArraySegment[byte]]::new($bytes), [Net.WebSockets.WebSocketMessageType]::Text, $true, $cts.Token).GetAwaiter().GetResult() | Out-Null
        $buffer = New-Object byte[] 65536
        while ($true) {
            $stream = New-Object IO.MemoryStream
            try {
                do {
                    $part = $socket.ReceiveAsync([ArraySegment[byte]]::new($buffer), $cts.Token).GetAwaiter().GetResult()
                    if ($part.MessageType -eq [Net.WebSockets.WebSocketMessageType]::Close) {
                        throw 'VM service closed the connection.'
                    }
                    $stream.Write($buffer, 0, $part.Count)
                    if ($stream.Length -gt 67108864) { throw 'VM response exceeded the capture limit.' }
                } until ($part.EndOfMessage)
                $reply = [Text.Encoding]::UTF8.GetString($stream.ToArray()) | ConvertFrom-Json
            } finally {
                $stream.Dispose()
            }
            if ($reply.id -ne $id) { continue }
            if ($null -ne $reply.error) {
                throw ('VM RPC {0} failed, code {1}.' -f $Method, $reply.error.code)
            }
            if ($null -eq $reply.result) { throw "VM RPC $Method returned no result." }
            return $reply.result
        }
    } finally {
        $cts.Dispose()
    }
}
$oldStreams = @()
$restoreStreams = $false
$oldWidgetTracing = $null
$restoreWidgetTracing = $false
$isolateId = $null
$target = Join-Path $env:TEMP 'ventio-debug-cpu-report.txt'
$notes = New-Object 'System.Collections.Generic.List[string]'
$rows = New-Object 'System.Collections.Generic.List[object]'
$count = 0
try {
    if (Test-Path -LiteralPath $target) { Remove-Item -LiteralPath $target -Force }
    $connect = New-Object System.Threading.CancellationTokenSource
    $connect.CancelAfter(10000)
    try {
        $socket.ConnectAsync($builder.Uri, $connect.Token).GetAwaiter().GetResult() | Out-Null
    } finally { $connect.Dispose() }
    $vm = Invoke-VMRpc 'getVM'
    $isolate = @($vm.isolates | Where-Object { $_.name -eq 'main' })
    if ($isolate.Count -ne 1) { throw 'Could not identify exactly one main isolate.' }
    $isolateId = $isolate[0].id
    try {
        $flags = Invoke-VMRpc 'getVMTimelineFlags'
        $oldStreams = @($flags.recordedStreams | Where-Object { $_ })
        $streams = @($oldStreams + @('Dart','Embedder','GC','Compiler') | Select-Object -Unique)
        $restoreStreams = $true
        Invoke-VMRpc 'setVMTimelineFlags' @{recordedStreams=$streams} | Out-Null
    } catch { $notes.Add('Timeline stream configuration unavailable; using current streams.') }
    try {
        $prior = Invoke-VMRpc 'ext.flutter.profileUserWidgetBuilds' @{isolateId=$isolateId}
        $oldWidgetTracing = [string]$prior.enabled
        if ($oldWidgetTracing -in @('true','false')) {
            $restoreWidgetTracing = $true
            Invoke-VMRpc 'ext.flutter.profileUserWidgetBuilds' @{isolateId=$isolateId;enabled='true'} | Out-Null
            $notes.Add('User-widget tracing enabled; tracing overhead affects durations.')
        }
    } catch { $notes.Add('User-widget tracing unavailable; framework timeline still requested.') }
    try {
        $pf = @((Invoke-VMRpc 'getFlagList').flags | Where-Object { $_.name -eq 'profiler' })
        if ($pf.Count -eq 1) { $notes.Add('VM profiler flag=' + $pf[0].valueAsString) }
    } catch { $notes.Add('VM profiler flag unavailable.') }
    Write-Host "Connected. For the next $Seconds seconds, switch to Ventio and reproduce the slow navigation/search."
    $start = [long](Invoke-VMRpc 'getVMTimelineMicros').timestamp
    Start-Sleep -Seconds $Seconds
    $finish = [long](Invoke-VMRpc 'getVMTimelineMicros').timestamp
    Write-Host 'Collecting framework timeline...'
    $timeline = Invoke-VMRpc 'getVMTimeline' @{timeOriginMicros=$start;timeExtentMicros=($finish-$start)}
    $events = @($timeline.traceEvents | Where-Object { $_ })
    $count = $events.Count
    $stacks = @{}
    foreach ($event in ($events | Sort-Object ts)) {
        $thread = "$($event.pid):$($event.tid)"
        if (-not $stacks.ContainsKey($thread)) {
            $stacks[$thread] = New-Object System.Collections.Stack
        }
        $stack = $stacks[$thread]
        $name = [string]$event.name
        $duration = 0L
        if ($event.ph -eq 'B') {
            $stack.Push($event)
            continue
        } elseif ($event.ph -eq 'E' -and $stack.Count -gt 0) {
            $begin = $stack.Pop()
            $name = [string]$begin.name
            $duration = [long]$event.ts - [long]$begin.ts
        } elseif ($event.ph -eq 'X') {
            $duration = [long]$event.dur
        }
        # Do not export event arguments, widget properties or raw trace data.
        if ($duration -ge 1000 -and $name -match '^[A-Za-z_][A-Za-z0-9_:. ()<>-]{0,100}$') {
            $rows.Add([pscustomobject]@{Event=$name;DurationMs=[math]::Round($duration/1000,2);Thread=$thread})
        }
    }
    if ($count -eq 0) { $notes.Add('No timeline events returned; capture cannot attribute latency.') }
} catch {
    $notes.Add('Capture failed: ' + $_.Exception.GetType().Name)
    if ($_.Exception.Message -match '^VM RPC [a-zA-Z.]+ failed, code [-0-9]+\.') {
        $notes.Add($Matches[0])
    }
} finally {
    if ($restoreWidgetTracing) {
        try { Invoke-VMRpc 'ext.flutter.profileUserWidgetBuilds' @{isolateId=$isolateId;enabled=$oldWidgetTracing} | Out-Null }
        catch { $notes.Add('Could not restore user-widget tracing.') }
    }
    if ($restoreStreams) {
        try { Invoke-VMRpc 'setVMTimelineFlags' @{recordedStreams=$oldStreams} | Out-Null }
        catch { $notes.Add('Could not restore timeline streams.') }
    }
    $socket.Dispose()
}
$report = @(
    'VENTIO DEBUG PERFORMANCE REPORT'
    ('timelineEvents={0} timedEvents={1}' -f $count,$rows.Count)
    ($notes -join [Environment]::NewLine)
    'TOP TIMELINE EVENTS (nested durations overlap; not additive)'
    ($rows | Sort-Object DurationMs -Descending | Select-Object -First 40 | Format-Table -AutoSize | Out-String -Width 180)
)
$report | Write-Output
$report | Set-Content -LiteralPath $target -Encoding UTF8
Write-Host "Report saved to: $target"
