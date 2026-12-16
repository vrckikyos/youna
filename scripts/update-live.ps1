# 소속 크리에이터가 지금 방송 중인지 확인해 live.json 으로 저장하고,
# 끝난 방송은 live-history.json 에 시작~종료 시각(한국 시간)으로 쌓아 둡니다.
# GitHub Actions 에서 약 10분마다 자동 실행됩니다 (.github/workflows/update-live.yml).
# 홈페이지는 live.json 을 읽어 크리에이터 사진 오른쪽 위에 LIVE(방송 중: 빨강, 아니면 회색)를 표시합니다.
#
# 시각의 정확도
#  - 치지직: 플랫폼이 알려 주는 시작/종료 시각을 그대로 기록 (정확)
#  - SOOP  : 시작 시각은 정확. 종료 시각은 누적 방송 시간이 늘어난 만큼으로 계산하고,
#            계산이 안 되면 꺼진 것을 발견한 시각으로 기록 (이때는 approx = true, 최대 10~20분 오차)
# 어떤 크리에이터의 상태를 못 읽으면 직전 값을 그대로 유지합니다.

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"
$root = Split-Path $PSScriptRoot -Parent
$configPath = Join-Path $root "channels.json"
$outPath = Join-Path $root "live.json"
$historyPath = Join-Path $root "live-history.json"

$ua = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130 Safari/537.36"
$headers = @{ "User-Agent" = $ua }
$fmt = "yyyy-MM-dd HH:mm:ss"
$kst = [DateTime]::UtcNow.AddHours(9)
$nowKst = $kst.ToString($fmt)

function Get-Json([string]$url) {
  $r = Invoke-WebRequest -Uri $url -Headers $headers -UseBasicParsing -TimeoutSec 20
  $ms = New-Object System.IO.MemoryStream
  $r.RawContentStream.Position = 0
  $r.RawContentStream.CopyTo($ms)
  return ([Text.Encoding]::UTF8.GetString($ms.ToArray()) | ConvertFrom-Json)
}

function Read-JsonFile([string]$path) {
  if (-not (Test-Path $path)) { return $null }
  return (Get-Content $path -Raw -Encoding UTF8 | ConvertFrom-Json)
}

function Write-JsonFile([string]$path, $obj) {
  $json = ConvertTo-Json -InputObject $obj -Depth 6
  [IO.File]::WriteAllText($path, $json + "`n", (New-Object Text.UTF8Encoding $false))
}

# ---------- 이전 상태 / 기록 불러오기 ----------
$prev = @{}
$old = Read-JsonFile $outPath
if ($old) { foreach ($p in $old.creators.PSObject.Properties) { $prev[$p.Name] = $p.Value } }

$history = New-Object System.Collections.ArrayList
$oldHist = Read-JsonFile $historyPath
if ($oldHist -and $oldHist.sessions) { foreach ($h in $oldHist.sessions) { [void]$history.Add($h) } }

function Test-InHistory([string]$name, [string]$start) {
  foreach ($h in $history) { if ($h.name -eq $name -and $h.start -eq $start) { return $true } }
  return $false
}

function Add-Session([string]$name, [string]$platform, [string]$start, [string]$end, [bool]$approx, [string]$title) {
  if (-not $start -or (Test-InHistory $name $start)) { return }
  [void]$history.Add([ordered]@{ name = $name; platform = $platform; start = $start; end = $end; approx = $approx; title = $title })
  Write-Host "    기록 추가: $name $start ~ $end"
}

function Get-Prop($obj, [string]$key) {
  if ($null -eq $obj) { return $null }
  $p = $obj.PSObject.Properties[$key]
  if ($p) { return $p.Value } else { return $null }
}

# ---------- 크리에이터별 확인 ----------
$config = Get-Content $configPath -Raw -Encoding UTF8 | ConvertFrom-Json
$creators = [ordered]@{}
foreach ($c in $config.creators) {
  $p = $prev[$c.name]
  try {
    $state = [ordered]@{ live = $false; url = ""; startedAt = ""; title = "" }

    if ($c.chzzk) {
      $state.url = "https://chzzk.naver.com/live/$($c.chzzk)"
      $j = (Get-Json "https://api.chzzk.naver.com/polling/v2/channels/$($c.chzzk)/live-status").content
      if (-not $j.status) { throw "치지직 status 없음" }
      if ($j.status -eq "OPEN") {
        $state.live = $true; $state.startedAt = [string]$j.openDate; $state.title = [string]$j.liveTitle
      } elseif ($j.openDate -and $j.closeDate) {
        # 마지막으로 끝난 방송 (확인 사이에 켰다 끈 짧은 방송도 여기서 잡힘)
        Add-Session $c.name "chzzk" ([string]$j.openDate) ([string]$j.closeDate) $false ([string]$j.liveTitle)
      }
    }

    if ($c.soop) {
      $d = Get-Json "https://chapi.sooplive.co.kr/api/$($c.soop)/station"
      if ($null -eq $d.station) { throw "SOOP station 정보 없음" }
      $soopUrl = "https://play.sooplive.co.kr/$($c.soop)"
      $start = [string]$d.station.broad_start
      $total = [int64]$d.station.total_broad_time
      if ($null -ne $d.broad) {
        $state.live = $true; $state.url = $soopUrl; $state.startedAt = $start; $state.title = [string]$d.broad.broad_title
      } else {
        if (-not $state.url) { $state.url = $soopUrl }
        # 직전에 방송 중이었거나, 확인 사이에 새 방송이 시작·종료됨 → 끝난 방송 기록
        $pStart = [string](Get-Prop $p "soopLastStart")
        $pTotal = Get-Prop $p "soopTotal"
        if ($start -and $pStart -and $start -ne $pStart -or ((Get-Prop $p "live") -eq $true -and $start)) {
          $end = $nowKst; $approx = $true
          if ($null -ne $pTotal -and $total -gt [int64]$pTotal) {
            $calc = [DateTime]::ParseExact($start, $fmt, $null).AddSeconds($total - [int64]$pTotal)
            if ($calc -le $kst.AddMinutes(1)) { $end = $calc.ToString($fmt); $approx = $false }
          }
          $t = [string](Get-Prop $p "title")
          Add-Session $c.name "soop" $start $end $approx $t
        }
      }
      $state.soopLastStart = $start
      $state.soopTotal = $total
    }

    $creators[$c.name] = $state
  } catch {
    Write-Host "  ! $($c.name): 확인 실패 ($($_.Exception.Message)) - 이전 값 유지"
    if ($p) { $creators[$c.name] = $p } else { $creators[$c.name] = [ordered]@{ live = $false; url = "" } }
  }
  $s = $creators[$c.name]
  Write-Host ("  {0}: {1}" -f $c.name, $(if ($s.live) { "LIVE (시작 $($s.startedAt))" } else { "-" }))
}

Write-JsonFile $outPath ([ordered]@{ "_설명" = "자동 생성 파일 (scripts/update-live.ps1). 직접 고치지 마세요."; creators = $creators })

$sorted = @($history | Sort-Object { $_.start })
Write-JsonFile $historyPath ([ordered]@{
  "_설명" = "끝난 방송 기록 (한국 시간). 자동 생성 파일 (scripts/update-live.ps1). approx=true 는 종료 시각이 최대 10~20분 오차가 있는 추정값.";
  sessions = $sorted
})
