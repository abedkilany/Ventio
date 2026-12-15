# Read-only sampling of an already-running local Flutter Debug VM.
# No tests, builds, VM settings, source changes, or uploads.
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
try {
    $connect = New-Object System.Threading.CancellationTokenSource
    $connect.CancelAfter(10000)
    try {
        $socket.ConnectAsync($builder.Uri, $connect.Token).GetAwaiter().GetResult() | Out-Null
    } finally { $connect.Dispose() }
    $vm = Invoke-VMRpc 'getVM'
    $isolate = @($vm.isolates | Where-Object { $_.name -eq 'main' })
    if ($isolate.Count -ne 1) {
        throw 'Could not identify exactly one main isolate; no capture was taken.'
    }
    $isolateId = $isolate[0].id
    Write-Host "Connected. For the next $Seconds seconds, switch to Ventio and reproduce the slow navigation/search."
    $start = [long](Invoke-VMRpc 'getVMTimelineMicros').timestamp
    Start-Sleep -Seconds $Seconds
    $finish = [long](Invoke-VMRpc 'getVMTimelineMicros').timestamp
    $totals = @{}
    $samples = 0L
    $covered = 0L
    # Read short chunks to bound JSON allocation in Windows PowerShell.
    for ($origin = $start; $origin -lt $finish; $origin += 3000000L) {
        $extent = [Math]::Min(3000000L, $finish - $origin)
        $profile = Invoke-VMRpc 'getCpuSamples' @{
            isolateId=$isolateId; timeOriginMicros=$origin; timeExtentMicros=$extent
        }
        if ($profile.type -ne 'CpuSamples') { throw 'VM did not return CPU samples.' }
        $samples += [long]$profile.sampleCount
        $covered += [long]$profile.timeExtentMicros
        foreach ($fn in $profile.functions) {
            $name = [string]$fn.function.name
            if ([string]::IsNullOrWhiteSpace($name)) { $name = '[unknown]' }
            $source = [string]$fn.resolvedUrl
            # Do not disclose local file paths or VM service credentials.
            if ($source -notmatch '^(package:|dart:)') { $source = '' }
            $key = "$name | $source"
            if (-not $totals.ContainsKey($key)) {
                $totals[$key] = [pscustomobject]@{Function=$name;Source=$source;Self=0L;Inclusive=0L}
            }
            $totals[$key].Self += [long]$fn.exclusiveTicks
            $totals[$key].Inclusive += [long]$fn.inclusiveTicks
        }
    }
    if ($samples -eq 0) { throw 'No CPU samples returned; profiler may be unavailable or buffer empty.' }
    $report = @(
        'VENTIO DEBUG CPU SAMPLE REPORT'
        ('requestedMs={0:N0} reportedCoverageMs={1:N0} samples={2}' -f (($finish-$start)/1000), ($covered/1000), $samples)
        'Percentages are sample shares, not elapsed wall-clock duration.'
        'TOP SELF (exclusive samples)'
        ($totals.Values | Sort-Object Self -Descending | Select-Object -First 25 | Format-Table -AutoSize | Out-String -Width 240)
        'TOP INCLUSIVE (samples in call stacks)'
        ($totals.Values | Sort-Object Inclusive -Descending | Select-Object -First 35 | Format-Table -AutoSize | Out-String -Width 240)
    )
    $report | Write-Output
    $target = Join-Path $env:TEMP 'ventio-debug-cpu-report.txt'
    $report | Set-Content -LiteralPath $target -Encoding UTF8
    Write-Host "Report saved to: $target"
} catch {
    # Avoid echoing the connection URL/token in network exceptions.
    if ($_.Exception.Message -match '^(VM RPC|VM did not|No CPU|Could not identify|VM service closed|VM response exceeded)') {
        Write-Error $_.Exception.Message -ErrorAction Continue
    } else {
        Write-Error ('Capture failed: ' + $_.Exception.GetType().Name) -ErrorAction Continue
    }
} finally {
    $socket.Dispose()
}
